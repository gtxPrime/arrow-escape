use crate::game_engine::{slice_track, ArrowAnim, ArrowSkin, GameSession};
use crate::model::{ArrowDirection, ArrowSpec, OrphanDotType, SnakeMechanic};
use glow::HasContext;
use std::f32::consts::TAU;

#[repr(C)]
#[derive(Clone, Copy, Debug)]
struct Vertex {
    pos: [f32; 2],
    aa: [f32; 2],
    color: [f32; 4],
}

#[derive(Default)]
struct MeshBuf {
    verts: Vec<Vertex>,
    indices: Vec<u32>,
}

impl MeshBuf {
    fn clear(&mut self) {
        self.verts.clear();
        self.indices.clear();
    }

    #[inline]
    fn push_v(&mut self, pos: (f32, f32), aa: (f32, f32), color: [f32; 4]) -> u32 {
        let idx = self.verts.len() as u32;
        self.verts.push(Vertex {
            pos: [pos.0, pos.1],
            aa: [aa.0, aa.1],
            color,
        });
        idx
    }

    #[inline]
    fn push_tri(&mut self, a: u32, b: u32, c: u32) {
        self.indices.push(a);
        self.indices.push(b);
        self.indices.push(c);
    }

    fn push_aa_circle(&mut self, center: (f32, f32), radius: f32, color: [f32; 4], segs: usize) {
        if radius <= 0.0 || color[3] <= 0.001 {
            return;
        }
        let aa_px = 1.15f32;
        let transparent = [color[0], color[1], color[2], 0.0];
        let c_idx = self.push_v(center, (0.0, 0.0), color);
        let base = self.verts.len() as u32;

        for i in 0..segs {
            let a = (i as f32 / segs as f32) * TAU;
            let (sa, ca) = a.sin_cos();
            let p = (center.0 + ca * radius, center.1 + sa * radius);
            self.push_v(p, (0.0, 0.0), color);
            self.push_v(p, (ca * aa_px, sa * aa_px), transparent);
        }

        for i in 0..segs {
            let next = (i + 1) % segs;
            let i0 = base + (i as u32) * 2;
            let o0 = i0 + 1;
            let i1 = base + (next as u32) * 2;
            let o1 = i1 + 1;
            self.push_tri(c_idx, i0, i1);
            self.push_tri(i0, o0, i1);
            self.push_tri(o0, o1, i1);
        }
    }

    fn push_aa_ring(&mut self, center: (f32, f32), radius: f32, half_thick: f32, color: [f32; 4], segs: usize) {
        let r_in = (radius - half_thick).max(0.0);
        let r_out = radius + half_thick;
        let aa_px = 1.15f32;
        let transparent = [color[0], color[1], color[2], 0.0];
        let base = self.verts.len() as u32;

        for i in 0..segs {
            let a = (i as f32 / segs as f32) * TAU;
            let (sa, ca) = a.sin_cos();
            let pin = (center.0 + ca * r_in, center.1 + sa * r_in);
            let pout = (center.0 + ca * r_out, center.1 + sa * r_out);
            self.push_v(pin, (-ca * aa_px, -sa * aa_px), transparent);
            self.push_v(pin, (0.0, 0.0), color);
            self.push_v(pout, (0.0, 0.0), color);
            self.push_v(pout, (ca * aa_px, sa * aa_px), transparent);
        }

        for i in 0..segs {
            let next = (i + 1) % segs;
            let a = base + (i as u32) * 4;
            let b = base + (next as u32) * 4;
            // inner fringe
            self.push_tri(a, a + 1, b);
            self.push_tri(a + 1, b + 1, b);
            // solid ring
            self.push_tri(a + 1, a + 2, b + 1);
            self.push_tri(a + 2, b + 2, b + 1);
            // outer fringe
            self.push_tri(a + 2, a + 3, b + 2);
            self.push_tri(a + 3, b + 3, b + 2);
        }
    }

    fn push_aa_segment(&mut self, a: (f32, f32), b: (f32, f32), half_w: f32, color: [f32; 4]) {
        let dx = b.0 - a.0;
        let dy = b.1 - a.1;
        let len = (dx * dx + dy * dy).sqrt();
        if len < 1e-5 {
            return;
        }
        let nx = -dy / len;
        let ny = dx / len;
        let aa_px = 1.15f32;
        let trans = [color[0], color[1], color[2], 0.0];

        let a_p = (a.0 + nx * half_w, a.1 + ny * half_w);
        let a_n = (a.0 - nx * half_w, a.1 - ny * half_w);
        let b_p = (b.0 + nx * half_w, b.1 + ny * half_w);
        let b_n = (b.0 - nx * half_w, b.1 - ny * half_w);

        let v0 = self.push_v(a_p, (nx * aa_px, ny * aa_px), trans);
        let v1 = self.push_v(a_p, (0.0, 0.0), color);
        let v2 = self.push_v(a_n, (0.0, 0.0), color);
        let v3 = self.push_v(a_n, (-nx * aa_px, -ny * aa_px), trans);

        let v4 = self.push_v(b_p, (nx * aa_px, ny * aa_px), trans);
        let v5 = self.push_v(b_p, (0.0, 0.0), color);
        let v6 = self.push_v(b_n, (0.0, 0.0), color);
        let v7 = self.push_v(b_n, (-nx * aa_px, -ny * aa_px), trans);

        self.push_tri(v0, v1, v4);
        self.push_tri(v1, v5, v4);
        self.push_tri(v1, v2, v5);
        self.push_tri(v2, v6, v5);
        self.push_tri(v2, v3, v6);
        self.push_tri(v3, v7, v6);
    }

    fn push_aa_polyline(&mut self, pts: &[(f32, f32)], half_w: f32, color: [f32; 4]) {
        if pts.is_empty() {
            return;
        }
        if pts.len() == 1 {
            self.push_aa_circle(pts[0], half_w, color, 12);
            return;
        }
        for i in 0..pts.len() - 1 {
            self.push_aa_segment(pts[i], pts[i + 1], half_w, color);
        }
        for &p in pts {
            self.push_aa_circle(p, half_w, color, 10);
        }
    }

    fn push_aa_triangle(&mut self, p0: (f32, f32), p1: (f32, f32), p2: (f32, f32), color: [f32; 4]) {
        let cx = (p0.0 + p1.0 + p2.0) / 3.0;
        let cy = (p0.1 + p1.1 + p2.1) / 3.0;
        let aa_px = 1.15f32;
        let trans = [color[0], color[1], color[2], 0.0];

        let out_dir = |p: (f32, f32)| -> (f32, f32) {
            let dx = p.0 - cx;
            let dy = p.1 - cy;
            let l = (dx * dx + dy * dy).sqrt().max(1e-5);
            (dx / l * aa_px, dy / l * aa_px)
        };

        let i0 = self.push_v(p0, (0.0, 0.0), color);
        let i1 = self.push_v(p1, (0.0, 0.0), color);
        let i2 = self.push_v(p2, (0.0, 0.0), color);

        let o0 = self.push_v(p0, out_dir(p0), trans);
        let o1 = self.push_v(p1, out_dir(p1), trans);
        let o2 = self.push_v(p2, out_dir(p2), trans);

        self.push_tri(i0, i1, i2);
        self.push_tri(i0, o0, i1);
        self.push_tri(o0, o1, i1);
        self.push_tri(i1, o1, i2);
        self.push_tri(o1, o2, i2);
        self.push_tri(i2, o2, i0);
        self.push_tri(o2, o0, i0);
    }

    fn push_aa_quad(&mut self, p0: (f32, f32), p1: (f32, f32), p2: (f32, f32), p3: (f32, f32), color: [f32; 4]) {
        self.push_aa_triangle(p0, p1, p2, color);
        self.push_aa_triangle(p0, p2, p3, color);
    }
}

pub struct BoardRenderer {
    program: glow::Program,
    vao: glow::VertexArray,
    static_vbo: glow::Buffer,
    static_ebo: glow::Buffer,
    static_index_count: i32,
    dynamic_vbo: glow::Buffer,
    dynamic_ebo: glow::Buffer,
    u_view_loc: Option<glow::UniformLocation>,
    u_screen_loc: Option<glow::UniformLocation>,
    static_mesh: MeshBuf,
    dynamic_mesh: MeshBuf,
}

impl BoardRenderer {
    pub unsafe fn new(gl: &glow::Context) -> Result<Self, String> {
        let is_gles = gl.version().is_embedded;
        let (vs_src, fs_src) = if is_gles {
            (
                r#"#version 300 es
                layout(location = 0) in vec2 a_pos;
                layout(location = 1) in vec2 a_aa;
                layout(location = 2) in vec4 a_color;
                uniform vec4 u_view;
                uniform vec2 u_screen;
                out vec4 v_color;
                void main() {
                    vec2 px = u_view.xy + a_pos * u_view.z + a_aa;
                    vec2 ndc = vec2(px.x / u_screen.x * 2.0 - 1.0, 1.0 - px.y / u_screen.y * 2.0);
                    gl_Position = vec4(ndc, 0.0, 1.0);
                    v_color = a_color;
                }"#,
                r#"#version 300 es
                precision mediump float;
                in vec4 v_color;
                out vec4 fragColor;
                void main() {
                    fragColor = v_color;
                }"#,
            )
        } else {
            (
                r#"#version 330 core
                layout(location = 0) in vec2 a_pos;
                layout(location = 1) in vec2 a_aa;
                layout(location = 2) in vec4 a_color;
                uniform vec4 u_view;
                uniform vec2 u_screen;
                out vec4 v_color;
                void main() {
                    vec2 px = u_view.xy + a_pos * u_view.z + a_aa;
                    vec2 ndc = vec2(px.x / u_screen.x * 2.0 - 1.0, 1.0 - px.y / u_screen.y * 2.0);
                    gl_Position = vec4(ndc, 0.0, 1.0);
                    v_color = a_color;
                }"#,
                r#"#version 330 core
                in vec4 v_color;
                out vec4 fragColor;
                void main() {
                    fragColor = v_color;
                }"#,
            )
        };

        let program = compile_program(gl, vs_src, fs_src)?;
        let vao = gl.create_vertex_array()?;
        let static_vbo = gl.create_buffer()?;
        let static_ebo = gl.create_buffer()?;
        let dynamic_vbo = gl.create_buffer()?;
        let dynamic_ebo = gl.create_buffer()?;

        let u_view_loc = gl.get_uniform_location(program, "u_view");
        let u_screen_loc = gl.get_uniform_location(program, "u_screen");

        Ok(Self {
            program,
            vao,
            static_vbo,
            static_ebo,
            static_index_count: 0,
            dynamic_vbo,
            dynamic_ebo,
            u_view_loc,
            u_screen_loc,
            static_mesh: MeshBuf::default(),
            dynamic_mesh: MeshBuf::default(),
        })
    }

    pub unsafe fn destroy(&self, gl: &glow::Context) {
        gl.delete_program(self.program);
        gl.delete_vertex_array(self.vao);
        gl.delete_buffer(self.static_vbo);
        gl.delete_buffer(self.static_ebo);
        gl.delete_buffer(self.dynamic_vbo);
        gl.delete_buffer(self.dynamic_ebo);
    }

    /// Rebuilds the cached static GPU VBO only when `session.static_dirty` is true.
    pub unsafe fn prepare(&mut self, gl: &glow::Context, session: &mut GameSession, time_sec: f32) {
        if session.static_dirty {
            self.static_mesh.clear();
            let n = session.level.grid_size as usize;

            // 1. Background grid dots
            let dot_col = [1.0, 1.0, 1.0, 0.24];
            for r in 0..n {
                for c in 0..n {
                    if session.level.mask[r * n + c] {
                        self.static_mesh.push_aa_circle(
                            (c as f32 + 0.5, r as f32 + 0.5),
                            0.055,
                            dot_col,
                            8,
                        );
                    }
                }
            }

            // 2. Unconsumed deflector dots
            for r in 0..n {
                for c in 0..n {
                    if let Some(dt) = session.active_dots[r * n + c] {
                        push_orphan_dot(&mut self.static_mesh, (c as f32 + 0.5, r as f32 + 0.5), dt);
                    }
                }
            }

            // 3. Static (Idle) arrows
            for arrow in &session.arrows {
                if !matches!(arrow.anim, ArrowAnim::Idle) {
                    continue;
                }
                let pts: Vec<(f32, f32)> = arrow
                    .spec
                    .path
                    .iter()
                    .map(|&(r, c)| (c as f32 + 0.5, r as f32 + 0.5))
                    .collect();
                push_arrow_body_and_head(
                    &mut self.static_mesh,
                    &pts,
                    &arrow.spec,
                    arrow.id,
                    session.skin,
                    false,
                );
            }

            upload_mesh(
                gl,
                self.static_vbo,
                self.static_ebo,
                &self.static_mesh,
                glow::STATIC_DRAW,
            );
            self.static_index_count = self.static_mesh.indices.len() as i32;
            session.static_dirty = false;
        }

        // Dynamic VBO: animating arrows + liquid flow + pops + hint + preview
        self.dynamic_mesh.clear();

        // Hint pulse
        for arrow in &session.arrows {
            if arrow.hint_timer > 0.0 && matches!(arrow.anim, ArrowAnim::Idle) {
                if let Some(&(hr, hc)) = arrow.spec.path.first() {
                    let phase = 3.2 - arrow.hint_timer;
                    let pulse = ((phase * TAU).sin() + 1.0) * 0.5;
                    let col = [1.0, 0.83, 0.37, 0.55 + pulse * 0.40];
                    self.dynamic_mesh.push_aa_ring(
                        (hc as f32 + 0.5, hr as f32 + 0.5),
                        0.62 + pulse * 0.18,
                        0.055,
                        col,
                        20,
                    );
                }
            }
        }

        // Liquid flow on idle arrows for flowing skins (batched into the single dynamic VBO!)
        if session.skin.has_flow() {
            for arrow in &session.arrows {
                if !matches!(arrow.anim, ArrowAnim::Idle) {
                    continue;
                }
                let pts: Vec<(f32, f32)> = arrow
                    .spec
                    .path
                    .iter()
                    .map(|&(r, c)| (c as f32 + 0.5, r as f32 + 0.5))
                    .collect();
                push_liquid_segments(
                    &mut self.dynamic_mesh,
                    &pts,
                    &arrow.liquid_segs,
                    session.flow_phase,
                    0.44 * 0.35 * 0.5,
                );
            }
        }

        // Animating arrows
        for arrow in &session.arrows {
            match &arrow.anim {
                ArrowAnim::Exiting {
                    progress,
                    track,
                    dist,
                    head_dist,
                    tail_dist,
                    consumed_dots,
                    ..
                } => {
                    let traveled = (progress * tail_dist).clamp(0.0, *tail_dist);
                    let anim_head = (head_dist - traveled).clamp(0.0, *head_dist);
                    let anim_tail = (tail_dist - traveled).clamp(0.0, *tail_dist);

                    for &(dr, dc, dt, d_dist) in consumed_dots {
                        if anim_head > d_dist {
                            push_orphan_dot(&mut self.dynamic_mesh, (dc as f32 + 0.5, dr as f32 + 0.5), dt);
                        }
                    }

                    let pts = slice_track(track, dist, anim_head, anim_tail);
                    if !pts.is_empty() {
                        push_arrow_body_and_head(
                            &mut self.dynamic_mesh,
                            &pts,
                            &arrow.spec,
                            arrow.id,
                            session.skin,
                            false,
                        );
                        if session.skin.has_flow() {
                            push_liquid_segments(
                                &mut self.dynamic_mesh,
                                &pts,
                                &arrow.liquid_segs,
                                session.flow_phase,
                                0.44 * 0.35 * 0.5,
                            );
                        }
                    }
                }
                ArrowAnim::Blocked {
                    time,
                    duration,
                    max_slide,
                    track,
                    dist,
                    head_dist,
                    tail_dist,
                } => {
                    let half = duration * 0.5;
                    let slide = if *time < half {
                        let t = (*time / half).clamp(0.0, 1.0);
                        let ease_out = 1.0 - (1.0 - t) * (1.0 - t);
                        ease_out * max_slide
                    } else {
                        let t = ((*time - half) / half).clamp(0.0, 1.0);
                        let ease_in = t * t;
                        (1.0 - ease_in) * max_slide
                    };
                    let traveled = slide.clamp(0.0, *tail_dist);
                    let anim_head = (head_dist - traveled).clamp(0.0, *head_dist);
                    let anim_tail = (tail_dist - traveled).clamp(0.0, *tail_dist);
                    let pts = slice_track(track, dist, anim_head, anim_tail);
                    if !pts.is_empty() {
                        push_arrow_body_and_head(
                            &mut self.dynamic_mesh,
                            &pts,
                            &arrow.spec,
                            arrow.id,
                            session.skin,
                            true,
                        );
                    }
                }
                ArrowAnim::LockedRattle { time } => {
                    let shake = (time * 50.0).sin() * 0.14 * (1.0 - time / 0.26);
                    let pts: Vec<(f32, f32)> = arrow
                        .spec
                        .path
                        .iter()
                        .map(|&(r, c)| (c as f32 + 0.5 + shake, r as f32 + 0.5))
                        .collect();
                    push_arrow_body_and_head(
                        &mut self.dynamic_mesh,
                        &pts,
                        &arrow.spec,
                        arrow.id,
                        session.skin,
                        true,
                    );
                }
                ArrowAnim::Idle | ArrowAnim::Gone => {}
            }
        }

        // Release-wave pop ripples
        for pop in &session.popping_cells {
            let t = (pop.elapsed / 0.55).clamp(0.0, 1.0);
            let wobble = 1.0 - t;
            let flare_scale = 1.0 + 0.85 * wobble * wobble;
            let center = (pop.col as f32 + 0.5, pop.row as f32 + 0.5);
            let dot_alpha = if t < 0.5 { 0.75 } else { 0.35 };
            self.dynamic_mesh
                .push_aa_circle(center, 0.055 * flare_scale, [1.0, 1.0, 1.0, dot_alpha], 10);

            let ring_alpha = 0.55 * (1.0 - t) * (1.0 - t);
            let ring_r = 0.09 + 0.20 * t;
            let ring_hw = 0.022 * (1.0 - t * 0.5);
            self.dynamic_mesh
                .push_aa_ring(center, ring_r, ring_hw, [1.0, 1.0, 1.0, ring_alpha], 16);
        }

        // Collision impact spotlight: colliding arrow, obstacle arrow, and exact hit point
        if let Some(ref col) = session.last_collision {
            let fade = (col.timer / 1.9).clamp(0.0, 1.0);
            let pulse = 0.65 + 0.35 * (time_sec * 11.0).sin().abs();

            // Highlight colliding pair / source arrow(s) in glowing red
            for &si in &col.source_arrows {
                if let Some(a) = session.arrows.get(si) {
                    if !matches!(a.anim, ArrowAnim::Gone) {
                        let pts: Vec<(f32, f32)> = a
                            .spec
                            .path
                            .iter()
                            .map(|&(r, c)| (c as f32 + 0.5, r as f32 + 0.5))
                            .collect();
                        let (dx, dy) = head_dir_vec(&pts, a.spec.direction);
                        let gcol = [1.0, 0.22, 0.22, 0.42 * fade * pulse];
                        self.dynamic_mesh.push_aa_polyline(&pts, 0.36, gcol);
                        push_caret(&mut self.dynamic_mesh, pts[0], dx, dy, 0.56, 0.58, 0.50, gcol);
                    }
                }
            }

            // Highlight obstacle blocker arrow(s) in bright amber-gold
            for &bi in &col.blocker_arrows {
                if let Some(a) = session.arrows.get(bi) {
                    if !matches!(a.anim, ArrowAnim::Gone) {
                        let pts: Vec<(f32, f32)> = a
                            .spec
                            .path
                            .iter()
                            .map(|&(r, c)| (c as f32 + 0.5, r as f32 + 0.5))
                            .collect();
                        let (dx, dy) = head_dir_vec(&pts, a.spec.direction);
                        let bcol = [1.0, 0.80, 0.18, 0.52 * fade * pulse];
                        self.dynamic_mesh.push_aa_polyline(&pts, 0.36, bcol);
                        push_caret(&mut self.dynamic_mesh, pts[0], dx, dy, 0.56, 0.58, 0.50, bcol);
                    }
                }
            }

            // Pulsing impact ring + X marker right at collision cell
            let ring_r = 0.48 + (1.0 - pulse) * 0.22;
            let ring_col = [1.0, 0.30, 0.24, 0.92 * fade];
            let x_col = [1.0, 0.92, 0.35, 0.95 * fade];
            self.dynamic_mesh.push_aa_ring((col.hit_x, col.hit_y), ring_r, 0.06, ring_col, 24);
            let xr = 0.24;
            self.dynamic_mesh.push_aa_segment(
                (col.hit_x - xr, col.hit_y - xr),
                (col.hit_x + xr, col.hit_y + xr),
                0.055,
                x_col,
            );
            self.dynamic_mesh.push_aa_segment(
                (col.hit_x - xr, col.hit_y + xr),
                (col.hit_x + xr, col.hit_y - xr),
                0.055,
                x_col,
            );
        }

        // Long-press glowing exit preview path
        if let Some((_, ref pts, blocked)) = session.preview_arrow {
            if pts.len() >= 2 {
                let pulse = 0.85 + 0.15 * (time_sec * 6.0).sin();
                let glow_col = if blocked {
                    [1.0, 0.23, 0.19, 0.32 * pulse]
                } else {
                    [0.20, 0.78, 0.35, 0.32 * pulse]
                };
                let core_col = if blocked {
                    [0.95, 0.24, 0.22, 0.95]
                } else {
                    [0.25, 0.90, 0.42, 0.95]
                };
                self.dynamic_mesh.push_aa_polyline(pts, 0.22, glow_col);
                self.dynamic_mesh.push_aa_polyline(pts, 0.045, core_col);
            }
        }

        upload_mesh(
            gl,
            self.dynamic_vbo,
            self.dynamic_ebo,
            &self.dynamic_mesh,
            glow::STREAM_DRAW,
        );
    }

    /// Executes 2 ultra-fast GPU draw calls (static + dynamic) inside the board viewport.
    pub unsafe fn draw(
        &self,
        gl: &glow::Context,
        origin_x_px: f32,
        origin_y_px: f32,
        cell_px: f32,
        screen_w_px: f32,
        screen_h_px: f32,
    ) {
        gl.use_program(Some(self.program));
        gl.enable(glow::BLEND);
        gl.blend_func(glow::SRC_ALPHA, glow::ONE_MINUS_SRC_ALPHA);
        gl.disable(glow::DEPTH_TEST);
        gl.disable(glow::CULL_FACE);

        if let Some(ref loc) = self.u_view_loc {
            gl.uniform_4_f32(Some(loc), origin_x_px, origin_y_px, cell_px, 0.0);
        }
        if let Some(ref loc) = self.u_screen_loc {
            gl.uniform_2_f32(Some(loc), screen_w_px.max(1.0), screen_h_px.max(1.0));
        }

        gl.bind_vertex_array(Some(self.vao));

        if self.static_index_count > 0 {
            bind_mesh_attribs(gl, self.static_vbo, self.static_ebo);
            gl.draw_elements(glow::TRIANGLES, self.static_index_count, glow::UNSIGNED_INT, 0);
        }

        let dyn_count = self.dynamic_mesh.indices.len() as i32;
        if dyn_count > 0 {
            bind_mesh_attribs(gl, self.dynamic_vbo, self.dynamic_ebo);
            gl.draw_elements(glow::TRIANGLES, dyn_count, glow::UNSIGNED_INT, 0);
        }

        gl.bind_vertex_array(None);
    }
}

unsafe fn upload_mesh(
    gl: &glow::Context,
    vbo: glow::Buffer,
    ebo: glow::Buffer,
    mesh: &MeshBuf,
    usage: u32,
) {
    gl.bind_buffer(glow::ARRAY_BUFFER, Some(vbo));
    let v_bytes = std::slice::from_raw_parts(
        mesh.verts.as_ptr() as *const u8,
        mesh.verts.len() * std::mem::size_of::<Vertex>(),
    );
    gl.buffer_data_u8_slice(glow::ARRAY_BUFFER, v_bytes, usage);

    gl.bind_buffer(glow::ELEMENT_ARRAY_BUFFER, Some(ebo));
    let i_bytes = std::slice::from_raw_parts(
        mesh.indices.as_ptr() as *const u8,
        mesh.indices.len() * std::mem::size_of::<u32>(),
    );
    gl.buffer_data_u8_slice(glow::ELEMENT_ARRAY_BUFFER, i_bytes, usage);
}

unsafe fn bind_mesh_attribs(gl: &glow::Context, vbo: glow::Buffer, ebo: glow::Buffer) {
    let stride = std::mem::size_of::<Vertex>() as i32;
    gl.bind_buffer(glow::ARRAY_BUFFER, Some(vbo));
    gl.bind_buffer(glow::ELEMENT_ARRAY_BUFFER, Some(ebo));

    gl.enable_vertex_attrib_array(0);
    gl.vertex_attrib_pointer_f32(0, 2, glow::FLOAT, false, stride, 0);

    gl.enable_vertex_attrib_array(1);
    gl.vertex_attrib_pointer_f32(1, 2, glow::FLOAT, false, stride, 8);

    gl.enable_vertex_attrib_array(2);
    gl.vertex_attrib_pointer_f32(2, 4, glow::FLOAT, false, stride, 16);
}

unsafe fn compile_program(gl: &glow::Context, vs_src: &str, fs_src: &str) -> Result<glow::Program, String> {
    let program = gl.create_program()?;
    let vs = gl.create_shader(glow::VERTEX_SHADER)?;
    gl.shader_source(vs, vs_src);
    gl.compile_shader(vs);
    if !gl.get_shader_compile_status(vs) {
        return Err(gl.get_shader_info_log(vs));
    }

    let fs = gl.create_shader(glow::FRAGMENT_SHADER)?;
    gl.shader_source(fs, fs_src);
    gl.compile_shader(fs);
    if !gl.get_shader_compile_status(fs) {
        return Err(gl.get_shader_info_log(fs));
    }

    gl.attach_shader(program, vs);
    gl.attach_shader(program, fs);
    gl.link_program(program);
    if !gl.get_program_link_status(program) {
        return Err(gl.get_program_info_log(program));
    }
    gl.detach_shader(program, vs);
    gl.detach_shader(program, fs);
    gl.delete_shader(vs);
    gl.delete_shader(fs);
    Ok(program)
}

const GROUP_COLORS: [[f32; 4]; 12] = [
    [1.00, 0.165, 0.294, 1.0], // #FF2A4B
    [0.161, 0.475, 1.00, 1.0], // #2979FF
    [0.00, 0.902, 0.463, 1.0], // #00E676
    [0.835, 0.00, 0.976, 1.0], // #D500F9
    [1.00, 0.545, 0.00, 1.0],  // #FF8B00
    [0.00, 0.898, 1.00, 1.0],  // #00E5FF
    [1.00, 0.322, 0.631, 1.0], // #FF52A1
    [1.00, 0.839, 0.00, 1.0],  // #FFD600
    [0.682, 0.918, 0.00, 1.0], // #AEEA00
    [0.114, 0.914, 0.714, 1.0],// #1DE9B6
    [0.459, 0.459, 1.00, 1.0], // #7575FF
    [1.00, 0.251, 0.506, 1.0], // #FF4081
];

const RAINBOW_COLORS: [[f32; 4]; 8] = [
    [1.00, 0.20, 0.294, 1.0],
    [1.00, 0.478, 0.00, 1.0],
    [1.00, 0.816, 0.00, 1.0],
    [0.00, 0.902, 0.463, 1.0],
    [0.00, 0.898, 1.00, 1.0],
    [0.161, 0.475, 1.00, 1.0],
    [0.659, 0.333, 0.969, 1.0],
    [1.00, 0.165, 0.553, 1.0],
];

const PASTEL_COLORS: [[f32; 4]; 7] = [
    [0.62, 0.92, 0.82, 1.0], // Mint
    [1.00, 0.72, 0.80, 1.0], // Rose
    [0.64, 0.82, 1.00, 1.0], // Sky
    [0.81, 0.71, 1.00, 1.0], // Lavender
    [1.00, 0.82, 0.64, 1.0], // Peach
    [0.99, 0.92, 0.58, 1.0], // Butter
    [0.72, 0.95, 0.66, 1.0], // Pistachio
];

fn arrow_color(spec: &ArrowSpec, arrow_id: usize, skin: ArrowSkin, is_blocked: bool) -> [f32; 4] {
    if is_blocked {
        return [0.85, 0.13, 0.04, 1.0];
    }
    if let Some(g) = spec.color_group {
        return GROUP_COLORS[(g as usize) % GROUP_COLORS.len()];
    }
    let seed = spec.path[0].0 as usize * 7 + spec.path[0].1 as usize * 13 + arrow_id;
    match skin {
        ArrowSkin::Rainbow => RAINBOW_COLORS[seed % RAINBOW_COLORS.len()],
        ArrowSkin::PastelPop => PASTEL_COLORS[seed % PASTEL_COLORS.len()],
        _ => [1.0, 1.0, 1.0, 1.0],
    }
}

fn outlined_skin_palette(skin: ArrowSkin, spec: &ArrowSpec) -> Option<([f32; 4], [f32; 4], [f32; 4])> {
    let group_tube = spec
        .color_group
        .map(|g| GROUP_COLORS[(g as usize) % GROUP_COLORS.len()]);
    match skin {
        ArrowSkin::LiquidNeon => Some((
            [1.0, 0.40, 0.52, 0.24],
            [1.0, 1.0, 1.0, 0.92],
            group_tube.unwrap_or([1.0, 0.09, 0.267, 1.0]),
        )),
        ArrowSkin::CyberCyan => Some((
            [0.05, 0.55, 1.0, 0.30],
            [0.75, 0.98, 1.0, 0.94],
            group_tube.unwrap_or([0.0, 0.85, 1.0, 1.0]),
        )),
        ArrowSkin::RoyalGold => Some((
            [0.55, 0.34, 0.04, 0.36],
            [1.0, 0.95, 0.72, 0.95],
            group_tube.unwrap_or([0.96, 0.68, 0.10, 1.0]),
        )),
        ArrowSkin::EmeraldVenom => Some((
            [0.06, 0.52, 0.22, 0.32],
            [0.78, 1.0, 0.85, 0.94],
            group_tube.unwrap_or([0.12, 0.84, 0.42, 1.0]),
        )),
        _ => None,
    }
}

fn head_dir_vec(pts: &[(f32, f32)], fallback: ArrowDirection) -> (f32, f32) {
    if pts.len() > 1 {
        let dx = pts[0].0 - pts[1].0;
        let dy = pts[0].1 - pts[1].1;
        let len = (dx * dx + dy * dy).sqrt();
        if len > 0.01 {
            return (dx / len, dy / len);
        }
    }
    let (dr, dc) = fallback.delta();
    (dc as f32, dr as f32)
}

fn push_caret(
    mesh: &mut MeshBuf,
    head: (f32, f32),
    dx: f32,
    dy: f32,
    tip_len: f32,
    hd: f32,
    hw: f32,
    color: [f32; 4],
) {
    let tip = (head.0 + dx * tip_len, head.1 + dy * tip_len);
    let base = (tip.0 - dx * hd, tip.1 - dy * hd);
    let (px, py) = (-dy, dx);
    let p0 = (base.0 + px * hw, base.1 + py * hw);
    let p2 = (base.0 - px * hw, base.1 - py * hw);
    mesh.push_aa_triangle(p0, tip, p2, color);
}

fn push_arrow_body_and_head(
    mesh: &mut MeshBuf,
    pts: &[(f32, f32)],
    spec: &ArrowSpec,
    arrow_id: usize,
    skin: ArrowSkin,
    is_blocked: bool,
) {
    if pts.is_empty() {
        return;
    }
    let (dx, dy) = head_dir_vec(pts, spec.direction);

    if !is_blocked {
        if let Some((halo, border, tube)) = outlined_skin_palette(skin, spec) {
            let sw = 0.44f32;
            mesh.push_aa_polyline(pts, sw * 0.58, halo);
            push_caret(mesh, pts[0], dx, dy, 0.52, 0.54, 0.46, halo);
            mesh.push_aa_polyline(pts, sw * 0.50, border);
            push_caret(mesh, pts[0], dx, dy, 0.50, 0.50, 0.42, border);

            mesh.push_aa_polyline(pts, sw * 0.41, tube);
            push_caret(mesh, pts[0], dx, dy, 0.48, 0.47, 0.37, tube);

            push_caret(mesh, pts[0], dx, dy, 0.34, 0.20, 0.115, [1.0, 1.0, 1.0, 1.0]);

            if spec.mechanic == SnakeMechanic::ColorLock {
                if let Some(g) = spec.color_group {
                    push_pair_badge(mesh, *pts.last().unwrap(), sw * 0.90, g);
                }
            }
            return;
        }
    }

    let sw = 0.30f32;
    let col = arrow_color(spec, arrow_id, skin, is_blocked);
    if !is_blocked && skin == ArrowSkin::PastelPop {
        mesh.push_aa_polyline(pts, sw * 0.62, [1.0, 1.0, 1.0, 0.85]);
        push_caret(mesh, pts[0], dx, dy, 0.49, 0.53, 0.45, [1.0, 1.0, 1.0, 0.85]);
    }
    mesh.push_aa_polyline(pts, sw * 0.5, col);
    push_caret(mesh, pts[0], dx, dy, 0.46, 0.50, 0.42, col);

    if spec.mechanic == SnakeMechanic::ColorLock {
        if let Some(g) = spec.color_group {
            push_pair_badge(mesh, *pts.last().unwrap(), sw * 0.90, g);
        }
    }
}

fn push_pair_badge(mesh: &mut MeshBuf, center: (f32, f32), r: f32, group_id: u8) {
    let color = GROUP_COLORS[(group_id as usize) % GROUP_COLORS.len()];
    let glyph = (group_id as usize / GROUP_COLORS.len()) % 3;
    mesh.push_aa_circle(center, r, [1.0, 1.0, 1.0, 0.96], 16);
    let g = r * 0.62;
    match glyph {
        0 => mesh.push_aa_ring(center, g * 0.80, r * 0.19, color, 14),
        1 => mesh.push_aa_triangle(
            (center.0, center.1 - g),
            (center.0 + 0.9 * g, center.1 + 0.7 * g),
            (center.0 - 0.9 * g, center.1 + 0.7 * g),
            color,
        ),
        _ => mesh.push_aa_quad(
            (center.0, center.1 - g),
            (center.0 + g, center.1),
            (center.0, center.1 + g),
            (center.0 - g, center.1),
            color,
        ),
    }
}

fn push_orphan_dot(mesh: &mut MeshBuf, center: (f32, f32), dt: OrphanDotType) {
    let Some(dir) = dt.to_direction() else { return };
    let gold = [1.0, 0.667, 0.0, 1.0];
    let outline = [0.0, 0.0, 0.0, 0.22];
    let white = [1.0, 1.0, 1.0, 1.0];

    mesh.push_aa_circle(center, 0.36, gold, 18);
    mesh.push_aa_ring(center, 0.36, 0.024, outline, 18);

    let (sa, ca) = dir.rotation_radians().sin_cos();
    let rot = |x: f32, y: f32| -> (f32, f32) {
        (center.0 + x * ca - y * sa, center.1 + x * sa + y * ca)
    };
    mesh.push_aa_segment(rot(-0.22, 0.0), rot(0.06, 0.0), 0.04, white);
    mesh.push_aa_triangle(rot(0.28, 0.0), rot(0.04, -0.18), rot(0.04, 0.18), white);
}

fn push_liquid_segments(
    mesh: &mut MeshBuf,
    pts: &[(f32, f32)],
    segs: &[(f32, f32)],
    flow_phase: f32,
    half_w: f32,
) {
    if pts.len() < 2 {
        return;
    }
    let mut dist = Vec::with_capacity(pts.len());
    dist.push(0.0f32);
    for i in 1..pts.len() {
        let dx = pts[i].0 - pts[i - 1].0;
        let dy = pts[i].1 - pts[i - 1].1;
        dist.push(dist[i - 1] + (dx * dx + dy * dy).sqrt());
    }
    let total = *dist.last().unwrap();
    if total <= 0.05 {
        return;
    }
    let col = [1.0, 1.0, 1.0, 0.96];
    for &(start_frac, len_frac) in segs {
        let seg_len = len_frac * total;
        let mut s = (start_frac * total - flow_phase * total) % total;
        if s < 0.0 {
            s += total;
        }
        let e = s + seg_len;
        if e <= total {
            let sub = slice_track(pts, &dist, s, e);
            mesh.push_aa_polyline(&sub, half_w, col);
        } else {
            let sub1 = slice_track(pts, &dist, s, total);
            mesh.push_aa_polyline(&sub1, half_w, col);
            let sub2 = slice_track(pts, &dist, 0.0, e - total);
            mesh.push_aa_polyline(&sub2, half_w, col);
        }
    }
}
