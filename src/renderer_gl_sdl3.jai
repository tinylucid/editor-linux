// Minimal OpenGL 3.3 Core renderer for SDL3 on Linux (Wayland/X11).
// Implements the 7 Editor.Renderer callbacks without depending on Simp/X11/GLX.
//
// Performs gamma-correct blending in a 16-bit floating-point linear framebuffer
// using pure gamma 2.2 (matching foot's gamma-correct-blending=yes pipeline):
//   1. Decode sRGB colors to linear: pow(c, 2.2)
//   2. Blend linear colors with raw linear FreeType glyph coverages (grayscale or LCD subpixel)
//   3. Resolve linear FBO to the swapchain with pow(c, 1.0 / 2.2)

Renderer_Frame_Stats :: struct {
    gpu_time_ms:     f64;
    swap_time_ms:    f64;
    draw_calls:      s32;
    vertices_drawn:  s32;
    atlas_uploads:   s32;
    fbo_reallocs:    s32;
}

renderer_get_frame_stats :: () -> Renderer_Frame_Stats {
    return .{
        gpu_time_ms    = renderer_state.last_gpu_time_ms,
        swap_time_ms   = renderer_state.last_swap_time_ms,
        draw_calls     = renderer_state.last_draw_calls,
        vertices_drawn = renderer_state.last_vertices_drawn,
        atlas_uploads  = renderer_state.last_atlas_uploads,
        fbo_reallocs   = renderer_state.last_fbo_reallocs,
    };
}

renderer_init :: (window: *SDL_Window) -> bool {
    SDL_GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(.CONTEXT_MINOR_VERSION, 3);
    SDL_GL_SetAttribute(.CONTEXT_PROFILE_MASK, cast(s32, SDL_GL_CONTEXT_PROFILE_CORE));
    SDL_GL_SetAttribute(.DOUBLEBUFFER, 1);

    gl_context := SDL_GL_CreateContext(window);
    if !gl_context {
        log_error("SDL_GL_CreateContext failed: %", to_string(SDL_GetError()));
        return false;
    }

    if !SDL_GL_MakeCurrent(window, gl_context) {
        log_error("SDL_GL_MakeCurrent failed: %", to_string(SDL_GetError()));
        return false;
    }

    // Enable VSync (best effort; override with EDITOR_BENCH_VSYNC=0 for uncapped benchmarking).
    vsync_interval: s32 = 1;
    vsync_env := getenv("EDITOR_BENCH_VSYNC");
    if vsync_env && to_string(vsync_env) == "0" {
        vsync_interval = 0;
    }
    SDL_GL_SetSwapInterval(vsync_interval);

    gl_load(*gl, SDL_GL_GetProcAddress);

    log("GL renderer: % (version %)", to_string(glGetString(GL_RENDERER)), to_string(glGetString(GL_VERSION)));

    renderer_state.window     = window;
    renderer_state.gl_context = gl_context;

    renderer_state.color_program         = compile_shader_program(COLOR_VERTEX_SHADER, COLOR_FRAGMENT_SHADER);
    renderer_state.text_program          = compile_shader_program(TEXTURE_VERTEX_SHADER, TEXT_FRAGMENT_SHADER);
    renderer_state.text_subpixel_program = compile_shader_program(TEXTURE_VERTEX_SHADER, TEXT_SUBPIXEL_FRAGMENT_SHADER);
    renderer_state.cursor_warp_program   = compile_shader_program(CURSOR_WARP_VERTEX_SHADER, CURSOR_WARP_FRAGMENT_SHADER);
    renderer_state.resolve_program       = compile_shader_program(RESOLVE_VERTEX_SHADER, RESOLVE_FRAGMENT_SHADER);

    if !renderer_state.color_program || !renderer_state.text_program || !renderer_state.text_subpixel_program || !renderer_state.cursor_warp_program || !renderer_state.resolve_program {
        log_error("Failed to compile OpenGL shaders.");
        return false;
    }

    renderer_state.color_viewport_loc         = glGetUniformLocation(renderer_state.color_program, "u_viewport_size");
    renderer_state.text_viewport_loc          = glGetUniformLocation(renderer_state.text_program, "u_viewport_size");
    renderer_state.text_sampler_loc           = glGetUniformLocation(renderer_state.text_program, "u_texture");
    renderer_state.text_subpixel_viewport_loc = glGetUniformLocation(renderer_state.text_subpixel_program, "u_viewport_size");
    renderer_state.text_subpixel_sampler_loc  = glGetUniformLocation(renderer_state.text_subpixel_program, "u_texture");
    renderer_state.cursor_warp_viewport_loc   = glGetUniformLocation(renderer_state.cursor_warp_program, "u_viewport_size");
    renderer_state.cursor_warp_p0_loc         = glGetUniformLocation(renderer_state.cursor_warp_program, "u_p0");
    renderer_state.cursor_warp_p1_loc         = glGetUniformLocation(renderer_state.cursor_warp_program, "u_p1");
    renderer_state.cursor_warp_p2_loc         = glGetUniformLocation(renderer_state.cursor_warp_program, "u_p2");
    renderer_state.cursor_warp_p3_loc         = glGetUniformLocation(renderer_state.cursor_warp_program, "u_p3");
    renderer_state.resolve_sampler_loc        = glGetUniformLocation(renderer_state.resolve_program, "u_linear_tex");

    glGenVertexArrays(1, *renderer_state.vao);
    glGenBuffers(1, *renderer_state.vbo);

    glBindVertexArray(renderer_state.vao);
    glBindBuffer(GL_ARRAY_BUFFER, renderer_state.vbo);
    glBufferData(GL_ARRAY_BUFFER, size_of(GL_Vertex) * MAX_VERTICES, null, GL_STREAM_DRAW);

    // layout(location = 0): vec2 a_pos
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, size_of(GL_Vertex), cast(*void, 0));

    // layout(location = 1): vec2 a_uv
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, size_of(GL_Vertex), cast(*void, size_of(f32) * 2));

    // layout(location = 2): vec4 a_color
    glEnableVertexAttribArray(2);
    glVertexAttribPointer(2, 4, GL_FLOAT, GL_FALSE, size_of(GL_Vertex), cast(*void, size_of(f32) * 4));

    glBindVertexArray(0);
    glBindBuffer(GL_ARRAY_BUFFER, 0);

    glGenFramebuffers(1, *renderer_state.linear_fbo);
    glGenTextures(1, *renderer_state.linear_color_tex);
    glGenQueries(GPU_QUERY_RING_SIZE, renderer_state.gpu_queries.data);

    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);

    renderer_update(window);
    return true;
}

renderer_shutdown :: () {
    glDeleteQueries(GPU_QUERY_RING_SIZE, renderer_state.gpu_queries.data);
    if renderer_state.linear_color_tex      glDeleteTextures(1, *renderer_state.linear_color_tex);
    if renderer_state.linear_fbo            glDeleteFramebuffers(1, *renderer_state.linear_fbo);
    if renderer_state.vbo                   glDeleteBuffers(1, *renderer_state.vbo);
    if renderer_state.vao                   glDeleteVertexArrays(1, *renderer_state.vao);
    if renderer_state.color_program         glDeleteProgram(renderer_state.color_program);
    if renderer_state.text_program          glDeleteProgram(renderer_state.text_program);
    if renderer_state.text_subpixel_program glDeleteProgram(renderer_state.text_subpixel_program);
    if renderer_state.cursor_warp_program   glDeleteProgram(renderer_state.cursor_warp_program);
    if renderer_state.resolve_program       glDeleteProgram(renderer_state.resolve_program);
    if renderer_state.gl_context            SDL_GL_DestroyContext(renderer_state.gl_context);
}

renderer_update :: (window: *SDL_Window) {
    w, h: s32;
    SDL_GetWindowSizeInPixels(window, *w, *h);
    w = max(w, 1);
    h = max(h, 1);

    // Grow-only 512px-aligned FBO backing texture: avoids reallocating a multi-megabyte
    // GL_RGBA16F render target and stalling on glCheckFramebufferStatus on every pixel of drag.
    if w > renderer_state.fbo_alloc_width || h > renderer_state.fbo_alloc_height {
        alloc_w := max(renderer_state.fbo_alloc_width,  ((w + 511) / 512) * 512);
        alloc_h := max(renderer_state.fbo_alloc_height, ((h + 511) / 512) * 512);

        renderer_state.fbo_alloc_width  = alloc_w;
        renderer_state.fbo_alloc_height = alloc_h;
        renderer_state.frame_fbo_reallocs += 1;

        glBindTexture(GL_TEXTURE_2D, renderer_state.linear_color_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA16F, cast(u32, alloc_w), cast(u32, alloc_h), 0, GL_RGBA, GL_HALF_FLOAT, null);

        glBindFramebuffer(GL_FRAMEBUFFER, renderer_state.linear_fbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, renderer_state.linear_color_tex, 0);

        status := glCheckFramebufferStatus(GL_FRAMEBUFFER);
        if status != GL_FRAMEBUFFER_COMPLETE {
            log_error("Linear FBO incomplete: 0x%", formatInt(status, base = 16));
        }

        glBindFramebuffer(GL_FRAMEBUFFER, 0);
    }

    renderer_state.viewport_width  = w;
    renderer_state.viewport_height = h;
    glViewport(0, 0, cast(u32, w), cast(u32, h));
}

renderer_create_texture_r8unorm :: (texture_id: Editor.Texture_ID, data: [] u8, width: s32, height: s32, filter: Editor.Texture_Filter) {
    gl_filter := cast(GLint, ifx filter == .NEAREST then GL_NEAREST else GL_LINEAR);

    gl_handle: GLuint;
    glGenTextures(1, *gl_handle);
    glBindTexture(GL_TEXTURE_2D, gl_handle);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, gl_filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, gl_filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, cast(u32, width), cast(u32, height), 0, GL_RED, GL_UNSIGNED_BYTE, data.data);

    tex := GL_Texture.{ gl_handle = gl_handle, width = width, height = height };
    table_set(*renderer_state.textures, texture_id, tex);
}

renderer_create_texture_rgba8unorm :: (texture_id: Editor.Texture_ID, data: [] u8, width: s32, height: s32, filter: Editor.Texture_Filter) {
    gl_filter := cast(GLint, ifx filter == .NEAREST then GL_NEAREST else GL_LINEAR);

    gl_handle: GLuint;
    glGenTextures(1, *gl_handle);
    glBindTexture(GL_TEXTURE_2D, gl_handle);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, gl_filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, gl_filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, cast(u32, width), cast(u32, height), 0, GL_RGBA, GL_UNSIGNED_BYTE, data.data);

    tex := GL_Texture.{ gl_handle = gl_handle, width = width, height = height };
    table_set(*renderer_state.textures, texture_id, tex);
}

renderer_update_texture_r8unorm :: (texture_id: Editor.Texture_ID, data: [] u8, update_rect: IRect) {
    ProfileZone("renderer_update_texture_r8unorm");

    texture := table_find_pointer(*renderer_state.textures, texture_id);
    if !texture {
        log_error("Can't update nonexistent texture: %", texture_id);
        return;
    }

    update_width  := update_rect.x1 - update_rect.x0;
    update_height := update_rect.y1 - update_rect.y0;
    if update_width == 0 || update_height == 0 {
        return;
    }

    glBindTexture(GL_TEXTURE_2D, texture.gl_handle);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, cast(u32, texture.width), cast(u32, texture.height), 0, GL_RED, GL_UNSIGNED_BYTE, data.data);
    renderer_state.frame_atlas_uploads += 1;
}

renderer_update_texture_rgba8unorm :: (texture_id: Editor.Texture_ID, data: [] u8, update_rect: IRect) {
    ProfileZone("renderer_update_texture_rgba8unorm");

    texture := table_find_pointer(*renderer_state.textures, texture_id);
    if !texture {
        log_error("Can't update nonexistent texture: %", texture_id);
        return;
    }

    update_width  := update_rect.x1 - update_rect.x0;
    update_height := update_rect.y1 - update_rect.y0;
    if update_width == 0 || update_height == 0 {
        return;
    }

    glBindTexture(GL_TEXTURE_2D, texture.gl_handle);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, cast(u32, texture.width), cast(u32, texture.height), 0, GL_RGBA, GL_UNSIGNED_BYTE, data.data);
    renderer_state.frame_atlas_uploads += 1;
}

renderer_begin_frame :: (clear_color: Vector4) {
    ProfileZone("renderer_begin_frame");

    renderer_state.num_vertices       = 0;
    renderer_state.pipeline           = .NONE;
    renderer_state.current_texture    = 0;
    renderer_state.frame_draw_calls   = 0;
    renderer_state.frame_vertices     = 0;

    // Collect any completed GPU timer query without stalling the pipeline.
    for i: 0..GPU_QUERY_RING_SIZE - 1 {
        idx := (renderer_state.gpu_query_write_index + i) % GPU_QUERY_RING_SIZE;
        if renderer_state.gpu_query_in_flight[idx] {
            available: GLint;
            glGetQueryObjectiv(renderer_state.gpu_queries[idx], GL_QUERY_RESULT_AVAILABLE, *available);
            if available {
                ns: GLuint64;
                glGetQueryObjectui64v(renderer_state.gpu_queries[idx], GL_QUERY_RESULT, *ns);
                renderer_state.last_gpu_time_ms = cast(f64, ns) / 1_000_000.0;
                renderer_state.gpu_query_in_flight[idx] = false;
            }
        }
    }

    write_idx := renderer_state.gpu_query_write_index;
    if !renderer_state.gpu_query_in_flight[write_idx] {
        glBeginQuery(GL_TIME_ELAPSED, renderer_state.gpu_queries[write_idx]);
        renderer_state.gpu_query_active = true;
    } else {
        renderer_state.gpu_query_active = false;
    }

    glBindFramebuffer(GL_FRAMEBUFFER, renderer_state.linear_fbo);
    glViewport(0, 0, cast(u32, renderer_state.viewport_width), cast(u32, renderer_state.viewport_height));
    glDisable(GL_SCISSOR_TEST);

    // Decode sRGB clear color to linear space using pure gamma 2.2 (matches foot).
    lr := Math.pow(max(clear_color.x, 0.0), 2.2);
    lg := Math.pow(max(clear_color.y, 0.0), 2.2);
    lb := Math.pow(max(clear_color.z, 0.0), 2.2);
    glClearColor(lr, lg, lb, clear_color.w);
    glClear(GL_COLOR_BUFFER_BIT);
}

renderer_submit_frame :: () {
    ProfileZone("renderer_submit_frame");

    renderer_flush();

    // Resolve linear GL_RGBA16F FBO -> sRGB swapchain using pure gamma 1/2.2.
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, cast(u32, renderer_state.viewport_width), cast(u32, renderer_state.viewport_height));
    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_BLEND);

    glUseProgram(renderer_state.resolve_program);
    glUniform1i(renderer_state.resolve_sampler_loc, 0);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, renderer_state.linear_color_tex);
    glBindVertexArray(renderer_state.vao);
    glDrawArrays(GL_TRIANGLES, 0, 3);

    if renderer_state.gpu_query_active {
        glEndQuery(GL_TIME_ELAPSED);
        write_idx := renderer_state.gpu_query_write_index;
        renderer_state.gpu_query_in_flight[write_idx] = true;
        renderer_state.gpu_query_write_index = (write_idx + 1) % GPU_QUERY_RING_SIZE;
        renderer_state.gpu_query_active = false;
    }

    swap_start := current_time_monotonic();
    SDL_GL_SwapWindow(renderer_state.window);
    swap_end := current_time_monotonic();

    renderer_state.last_swap_time_ms   = to_float64_seconds(swap_end - swap_start) * 1000.0;
    renderer_state.last_draw_calls     = renderer_state.frame_draw_calls + 1;
    renderer_state.last_vertices_drawn = renderer_state.frame_vertices + 3;
    renderer_state.last_atlas_uploads  = renderer_state.frame_atlas_uploads;
    renderer_state.last_fbo_reallocs   = renderer_state.frame_fbo_reallocs;
    renderer_state.frame_atlas_uploads = 0;
    renderer_state.frame_fbo_reallocs  = 0;
}

renderer_draw :: (render_commands: [] Editor.Render_Command) {
    ProfileZone("renderer_draw");

    for render_commands {
        if #complete it.type == {
            case .DRAW_COLOR_RECT; {
                if renderer_state.pipeline != .COLOR {
                    renderer_flush();
                    renderer_state.pipeline = .COLOR;
                }

                push_quad(
                    it.rect.x0, it.rect.y0, it.rect.x1, it.rect.y1,
                    0, 0, 0, 0,
                    it.color,
                );
            }

            case .DRAW_TEXT; {
                texture := table_find_pointer(*renderer_state.textures, it.texture_id);
                if !texture continue;

                if renderer_state.pipeline != .TEXT || renderer_state.current_texture != texture.gl_handle {
                    renderer_flush();
                    renderer_state.pipeline        = .TEXT;
                    renderer_state.current_texture = texture.gl_handle;
                }

                push_quad(
                    it.rect.x0, it.rect.y0, it.rect.x1, it.rect.y1,
                    it.texture_rect.x0, it.texture_rect.y0, it.texture_rect.x1, it.texture_rect.y1,
                    it.color,
                );
            }

            case .DRAW_TEXT_SUBPIXEL; {
                texture := table_find_pointer(*renderer_state.textures, it.texture_id);
                if !texture continue;

                if renderer_state.pipeline != .TEXT_SUBPIXEL || renderer_state.current_texture != texture.gl_handle {
                    renderer_flush();
                    renderer_state.pipeline        = .TEXT_SUBPIXEL;
                    renderer_state.current_texture = texture.gl_handle;
                }

                push_quad(
                    it.rect.x0, it.rect.y0, it.rect.x1, it.rect.y1,
                    it.texture_rect.x0, it.texture_rect.y0, it.texture_rect.x1, it.texture_rect.y1,
                    it.color,
                );
            }

            case .SET_SCISSOR; {
                renderer_flush();
                glEnable(GL_SCISSOR_TEST);

                x0 := cast(s32, it.rect.x0);
                y0 := cast(s32, it.rect.y0);
                x1 := cast(s32, it.rect.x1);
                y1 := cast(s32, it.rect.y1);

                w := cast(u32, max(x1 - x0, 0));
                h := cast(u32, max(y1 - y0, 0));
                glScissor(x0, renderer_state.viewport_height - y1, w, h);
            }

            case .DRAW_WARPED_CURSOR; {
                renderer_flush();
                renderer_state.pipeline = .NONE;

                p0x := it.rect.x0;         p0y := it.rect.y0;
                p1x := it.rect.x1;         p1y := it.rect.y1;
                p2x := it.texture_rect.x0; p2y := it.texture_rect.y0;
                p3x := it.texture_rect.x1; p3y := it.texture_rect.y1;

                pad :: 2.0;
                min_x := min(min(p0x, p1x), min(p2x, p3x)) - pad;
                min_y := min(min(p0y, p1y), min(p2y, p3y)) - pad;
                max_x := max(max(p0x, p1x), max(p2x, p3x)) + pad;
                max_y := max(max(p0y, p1y), max(p2y, p3y)) + pad;

                c := it.color;
                verts := GL_Vertex.[
                    .{ min_x, min_y, 0, 0, c.x, c.y, c.z, c.w },
                    .{ min_x, max_y, 0, 0, c.x, c.y, c.z, c.w },
                    .{ max_x, max_y, 0, 0, c.x, c.y, c.z, c.w },
                    .{ min_x, min_y, 0, 0, c.x, c.y, c.z, c.w },
                    .{ max_x, max_y, 0, 0, c.x, c.y, c.z, c.w },
                    .{ max_x, min_y, 0, 0, c.x, c.y, c.z, c.w },
                ];

                vw := cast(f32, renderer_state.viewport_width);
                vh := cast(f32, renderer_state.viewport_height);

                glEnable(GL_BLEND);
                glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
                glUseProgram(renderer_state.cursor_warp_program);
                glUniform2f(renderer_state.cursor_warp_viewport_loc, vw, vh);
                glUniform2f(renderer_state.cursor_warp_p0_loc, p0x, p0y);
                glUniform2f(renderer_state.cursor_warp_p1_loc, p1x, p1y);
                glUniform2f(renderer_state.cursor_warp_p2_loc, p2x, p2y);
                glUniform2f(renderer_state.cursor_warp_p3_loc, p3x, p3y);

                glBindVertexArray(renderer_state.vao);
                glBindBuffer(GL_ARRAY_BUFFER, renderer_state.vbo);
                glBufferData(GL_ARRAY_BUFFER, size_of(GL_Vertex) * 6, verts.data, GL_STREAM_DRAW);
                glDrawArrays(GL_TRIANGLES, 0, 6);

                renderer_state.frame_draw_calls += 1;
                renderer_state.frame_vertices   += 6;
            }
        }
    }
}

#scope_file

MAX_VERTICES :: 65536;
GPU_QUERY_RING_SIZE :: 4;

GL_Vertex :: struct {
    x, y:       f32;
    u, v:       f32;
    r, g, b, a: f32;
}

GL_Texture :: struct {
    gl_handle: GLuint;
    width:     s32;
    height:    s32;
}

Pipeline :: enum {
    NONE;
    COLOR;
    TEXT;
    TEXT_SUBPIXEL;
}

Renderer_State :: struct {
    window:     *SDL_Window;
    gl_context: SDL_GLContext;

    viewport_width:  s32 = 1;
    viewport_height: s32 = 1;

    linear_fbo:       GLuint;
    linear_color_tex: GLuint;
    fbo_alloc_width:  s32;
    fbo_alloc_height: s32;

    vao: GLuint;
    vbo: GLuint;

    color_program:         GLuint;
    text_program:          GLuint;
    text_subpixel_program: GLuint;
    cursor_warp_program:   GLuint;
    resolve_program:       GLuint;

    color_viewport_loc:         GLint = -1;
    text_viewport_loc:          GLint = -1;
    text_sampler_loc:           GLint = -1;
    text_subpixel_viewport_loc: GLint = -1;
    text_subpixel_sampler_loc:  GLint = -1;
    cursor_warp_viewport_loc:   GLint = -1;
    cursor_warp_p0_loc:         GLint = -1;
    cursor_warp_p1_loc:         GLint = -1;
    cursor_warp_p2_loc:         GLint = -1;
    cursor_warp_p3_loc:         GLint = -1;
    resolve_sampler_loc:        GLint = -1;

    textures: Table(Editor.Texture_ID, GL_Texture);

    pipeline:        Pipeline = .NONE;
    current_texture: GLuint;

    num_vertices: s32;
    vertices:     [MAX_VERTICES] GL_Vertex;

    gpu_queries:           [GPU_QUERY_RING_SIZE] GLuint;
    gpu_query_in_flight:   [GPU_QUERY_RING_SIZE] bool;
    gpu_query_write_index: s32;
    gpu_query_active:      bool;

    frame_draw_calls:    s32;
    frame_vertices:      s32;
    frame_atlas_uploads: s32;
    frame_fbo_reallocs:  s32;

    last_gpu_time_ms:    f64;
    last_swap_time_ms:   f64;
    last_draw_calls:     s32;
    last_vertices_drawn: s32;
    last_atlas_uploads:  s32;
    last_fbo_reallocs:   s32;
}

renderer_state: Renderer_State;

push_quad :: inline (x0: f32, y0: f32, x1: f32, y1: f32, u0: f32, v0: f32, u1: f32, v1: f32, c: Vector4) {
    if renderer_state.num_vertices + 6 > MAX_VERTICES {
        renderer_flush();
    }

    v := renderer_state.vertices.data + renderer_state.num_vertices;
    v[0] = .{ x0, y0, u0, v0, c.x, c.y, c.z, c.w };
    v[1] = .{ x0, y1, u0, v1, c.x, c.y, c.z, c.w };
    v[2] = .{ x1, y1, u1, v1, c.x, c.y, c.z, c.w };

    v[3] = .{ x0, y0, u0, v0, c.x, c.y, c.z, c.w };
    v[4] = .{ x1, y1, u1, v1, c.x, c.y, c.z, c.w };
    v[5] = .{ x1, y0, u1, v0, c.x, c.y, c.z, c.w };

    renderer_state.num_vertices += 6;
}

renderer_flush :: () {
    if renderer_state.num_vertices == 0 return;

    vw := cast(f32, renderer_state.viewport_width);
    vh := cast(f32, renderer_state.viewport_height);

    glEnable(GL_BLEND);

    if renderer_state.pipeline == {
        case .COLOR; {
            glUseProgram(renderer_state.color_program);
            glUniform2f(renderer_state.color_viewport_loc, vw, vh);
            glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        }
        case .TEXT; {
            glUseProgram(renderer_state.text_program);
            glUniform2f(renderer_state.text_viewport_loc, vw, vh);
            glUniform1i(renderer_state.text_sampler_loc, 0);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, renderer_state.current_texture);
            glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        }
        case .TEXT_SUBPIXEL; {
            glUseProgram(renderer_state.text_subpixel_program);
            glUniform2f(renderer_state.text_subpixel_viewport_loc, vw, vh);
            glUniform1i(renderer_state.text_subpixel_sampler_loc, 0);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, renderer_state.current_texture);
            glBlendFunc(GL_SRC1_COLOR, GL_ONE_MINUS_SRC1_COLOR);
        }
        case; {
            renderer_state.num_vertices = 0;
            return;
        }
    }

    glBindVertexArray(renderer_state.vao);
    glBindBuffer(GL_ARRAY_BUFFER, renderer_state.vbo);
    // Stream-orphan with exact byte count so Mesa never stalls on an in-flight VBO.
    glBufferData(GL_ARRAY_BUFFER, size_of(GL_Vertex) * renderer_state.num_vertices, renderer_state.vertices.data, GL_STREAM_DRAW);
    glDrawArrays(GL_TRIANGLES, 0, cast(u32, renderer_state.num_vertices));

    renderer_state.frame_draw_calls += 1;
    renderer_state.frame_vertices   += renderer_state.num_vertices;
    renderer_state.num_vertices      = 0;
}

compile_shader :: (shader_type: GLenum, source: string) -> GLuint {
    shader := glCreateShader(shader_type);
    src_ptr := source.data;
    src_len := cast(GLint, source.count);
    glShaderSource(shader, 1, *src_ptr, *src_len);
    glCompileShader(shader);

    status: GLint;
    glGetShaderiv(shader, GL_COMPILE_STATUS, *status);
    if status == 0 {
        buf: [1024] u8;
        length: GLsizei;
        glGetShaderInfoLog(shader, buf.count, *length, buf.data);
        log_error("OpenGL shader compile error:\n%", string.{ count = length, data = buf.data });
        glDeleteShader(shader);
        return 0;
    }

    return shader;
}

compile_shader_program :: (vertex_src: string, fragment_src: string) -> GLuint {
    vs := compile_shader(GL_VERTEX_SHADER, vertex_src);
    if !vs return 0;
    defer glDeleteShader(vs);

    fs := compile_shader(GL_FRAGMENT_SHADER, fragment_src);
    if !fs return 0;
    defer glDeleteShader(fs);

    program := glCreateProgram();
    glAttachShader(program, vs);
    glAttachShader(program, fs);
    glLinkProgram(program);

    status: GLint;
    glGetProgramiv(program, GL_LINK_STATUS, *status);
    if status == 0 {
        buf: [1024] u8;
        length: GLsizei;
        glGetProgramInfoLog(program, buf.count, *length, buf.data);
        log_error("OpenGL program link error:\n%", string.{ count = length, data = buf.data });
        glDeleteProgram(program);
        return 0;
    }

    return program;
}

COLOR_VERTEX_SHADER :: #string END
#version 330 core
layout(location = 0) in vec2 a_pos;
layout(location = 2) in vec4 a_color;

uniform vec2 u_viewport_size;

out vec4 v_color;

void main() {
    vec2 ndc = (a_pos / u_viewport_size) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    v_color = a_color;
}
END

COLOR_FRAGMENT_SHADER :: #string END
#version 330 core
in vec4 v_color;
out vec4 f_color;

void main() {
    vec3 linear_rgb = pow(max(v_color.rgb, vec3(0.0)), vec3(2.2));
    f_color = vec4(linear_rgb, v_color.a);
}
END

TEXTURE_VERTEX_SHADER :: #string END
#version 330 core
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_uv;
layout(location = 2) in vec4 a_color;

uniform vec2 u_viewport_size;

out vec2 v_uv;
out vec4 v_color;

void main() {
    vec2 ndc = (a_pos / u_viewport_size) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    v_uv = a_uv;
    v_color = a_color;
}
END

TEXT_FRAGMENT_SHADER :: #string END
#version 330 core
in vec2 v_uv;
in vec4 v_color;
out vec4 f_color;

uniform sampler2D u_texture;

void main() {
    float coverage = texture(u_texture, v_uv).r;
    vec3 linear_rgb = pow(max(v_color.rgb, vec3(0.0)), vec3(2.2));
    f_color = vec4(linear_rgb, v_color.a * coverage);
}
END

TEXT_SUBPIXEL_FRAGMENT_SHADER :: #string END
#version 330 core
in vec2 v_uv;
in vec4 v_color;

layout(location = 0, index = 0) out vec4 f_color;
layout(location = 0, index = 1) out vec4 f_blend;

uniform sampler2D u_texture;

void main() {
    vec3 coverage = texture(u_texture, v_uv).rgb;
    vec3 linear_rgb = pow(max(v_color.rgb, vec3(0.0)), vec3(2.2));
    f_color = vec4(linear_rgb, v_color.a);
    f_blend = vec4(coverage * v_color.a, 1.0);
}
END

CURSOR_WARP_VERTEX_SHADER :: #string END
#version 330 core
layout(location = 0) in vec2 a_pos;
layout(location = 2) in vec4 a_color;

uniform vec2 u_viewport_size;

out vec2 v_pixel_pos;
out vec4 v_color;

void main() {
    vec2 ndc = (a_pos / u_viewport_size) * 2.0 - 1.0;
    gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
    v_pixel_pos = a_pos;
    v_color = a_color;
}
END

CURSOR_WARP_FRAGMENT_SHADER :: #string END
#version 330 core
in vec2 v_pixel_pos;
in vec4 v_color;
out vec4 f_color;

uniform vec2 u_p0;
uniform vec2 u_p1;
uniform vec2 u_p2;
uniform vec2 u_p3;

// Exact signed distance to an arbitrary 4-corner polygon (negative inside, positive outside).
float sd_quad(vec2 p, vec2 v0, vec2 v1, vec2 v2, vec2 v3) {
    vec2 v[4] = vec2[4](v0, v1, v2, v3);
    float d = dot(p - v[0], p - v[0]);
    float s = 1.0;
    for (int i = 0, j = 3; i < 4; j = i, i++) {
        vec2 e = v[j] - v[i];
        vec2 w = p - v[i];
        float denom = max(dot(e, e), 1e-6);
        vec2 b = w - e * clamp(dot(w, e) / denom, 0.0, 1.0);
        d = min(d, dot(b, b));
        bvec3 c = bvec3(p.y >= v[i].y, p.y < v[j].y, e.x * w.y > e.y * w.x);
        if (all(c) || all(not(c))) s *= -1.0;
    }
    return s * sqrt(d);
}

void main() {
    float sdf = sd_quad(v_pixel_pos, u_p0, u_p1, u_p2, u_p3);
    float coverage = clamp(0.5 - sdf, 0.0, 1.0);
    if (coverage <= 0.0) discard;

    vec3 linear_rgb = pow(max(v_color.rgb, vec3(0.0)), vec3(2.2));
    f_color = vec4(linear_rgb, v_color.a * coverage);
}
END

RESOLVE_VERTEX_SHADER :: #string END
#version 330 core
void main() {
    vec2 pos = vec2((gl_VertexID & 1) * 4 - 1, (gl_VertexID & 2) * 2 - 1);
    gl_Position = vec4(pos, 0.0, 1.0);
}
END

RESOLVE_FRAGMENT_SHADER :: #string END
#version 330 core
out vec4 f_color;

uniform sampler2D u_linear_tex;

void main() {
    vec3 linear_rgb = texelFetch(u_linear_tex, ivec2(gl_FragCoord.xy), 0).rgb;
    vec3 srgb = pow(max(linear_rgb, vec3(0.0)), vec3(1.0 / 2.2));
    f_color = vec4(srgb, 1.0);
}
END
