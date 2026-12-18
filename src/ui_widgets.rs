use egui::{
    Align, Align2, Color32, CornerRadius, FontFamily, FontId, Layout, Mesh, Pos2, Rect, Response, Sense, Shape, Stroke, StrokeKind, Ui, Vec2,
};
use std::f32::consts::{FRAC_PI_2, PI};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VectorIcon {
    Settings,
    Calendar,
    Coin,
    Heart,
    HeartOutline,
    Lightbulb,
    Play,
    Grid,
    Cart,
    Palette,
    BowArrow,
    VolumeOn,
    VolumeOff,
    Vibrate,
    Help,
    Pause,
    Back,
    Lock,
    Star,
    StarOutline,
    Flame,
    Zap,
    Book,
    Hourglass,
    Check,
    Refresh,
    Home,
    Shield,
    NavArrow,
    Plus,
    Party,
    Trophy,
}

pub fn paint_vertical_gradient(painter: &egui::Painter, rect: Rect, top: Color32, mid: Color32, bot: Color32) {
    let mut mesh = Mesh::default();
    let mid_y = rect.center().y;
    mesh.colored_vertex(rect.left_top(), top);
    mesh.colored_vertex(rect.right_top(), top);
    mesh.colored_vertex(Pos2::new(rect.left(), mid_y), mid);
    mesh.colored_vertex(Pos2::new(rect.right(), mid_y), mid);
    mesh.colored_vertex(rect.left_bottom(), bot);
    mesh.colored_vertex(rect.right_bottom(), bot);
    mesh.add_triangle(0, 1, 2);
    mesh.add_triangle(1, 3, 2);
    mesh.add_triangle(2, 3, 4);
    mesh.add_triangle(3, 5, 4);
    painter.add(Shape::mesh(mesh));
}

pub fn paint_rounded_gradient(
    painter: &egui::Painter,
    rect: Rect,
    radius: f32,
    top: Color32,
    bot: Color32,
) {
    // Approximate rounded vertical gradient cleanly via multi-strip mesh or clipped shape
    let r = radius.min(rect.width() * 0.5).min(rect.height() * 0.5);
    let steps = 8usize;
    let mut mesh = Mesh::default();
    // Build rounded rect fan strip per horizontal slice
    let seg_corner = 4usize;
    let mut left_pts = Vec::new();
    let mut right_pts = Vec::new();

    // Top rounded arc
    for i in 0..=seg_corner {
        let a = PI + (i as f32 / seg_corner as f32) * FRAC_PI_2;
        let y = rect.top() + r + a.sin() * r;
        let x_off = r + a.cos() * r;
        left_pts.push((rect.left() + x_off, y));
        right_pts.push((rect.right() - x_off, y));
    }
    // Bottom rounded arc
    for i in 0..=seg_corner {
        let a = FRAC_PI_2 + (i as f32 / seg_corner as f32) * FRAC_PI_2;
        let y = rect.bottom() - r + a.sin() * r;
        let x_off = r - a.cos() * r;
        left_pts.push((rect.left() + x_off, y));
        right_pts.push((rect.right() - x_off, y));
    }
    let _ = steps;
    let h = rect.height().max(1.0);
    for i in 0..left_pts.len() {
        let t = ((left_pts[i].1 - rect.top()) / h).clamp(0.0, 1.0);
        let col = lerp_color(top, bot, t);
        mesh.colored_vertex(Pos2::new(left_pts[i].0, left_pts[i].1), col);
        mesh.colored_vertex(Pos2::new(right_pts[i].0, right_pts[i].1), col);
    }
    for i in 0..(left_pts.len() - 1) {
        let idx = (i * 2) as u32;
        mesh.add_triangle(idx, idx + 1, idx + 2);
        mesh.add_triangle(idx + 1, idx + 3, idx + 2);
    }
    painter.add(Shape::mesh(mesh));
}

#[inline]
pub fn lerp_color(a: Color32, b: Color32, t: f32) -> Color32 {
    let f = |x: u8, y: u8| -> u8 { (x as f32 + (y as f32 - x as f32) * t).round().clamp(0.0, 255.0) as u8 };
    Color32::from_rgba_unmultiplied(f(a.r(), b.r()), f(a.g(), b.g()), f(a.b(), b.b()), f(a.a(), b.a()))
}

pub fn paint_menu_background(painter: &egui::Painter, rect: Rect) {
    paint_vertical_gradient(
        painter,
        rect,
        Color32::from_rgb(0x26, 0x12, 0x47),
        Color32::from_rgb(0x1E, 0x0E, 0x3B),
        Color32::from_rgb(0x14, 0x08, 0x2B),
    );

    // Subtle Cross / Dot checkerboard grid every 48dp
    let spacing = 48.0;
    let dot_col = Color32::from_rgba_unmultiplied(0x5A, 0x3E, 0x8A, 64);
    let cross_col = Color32::from_rgba_unmultiplied(0x6B, 0x4C, 0xA3, 76);
    let mut row = 0;
    let mut y = rect.top() + spacing;
    while y < rect.bottom() {
        let mut col = 0;
        let mut x = rect.left() + spacing * 0.5;
        while x < rect.right() {
            if (row + col) % 2 == 0 {
                let cs = 4.0;
                painter.line_segment([Pos2::new(x - cs, y), Pos2::new(x + cs, y)], Stroke::new(1.2_f32, cross_col));
                painter.line_segment([Pos2::new(x, y - cs), Pos2::new(x, y + cs)], Stroke::new(1.2_f32, cross_col));
            } else {
                painter.circle_filled(Pos2::new(x, y), 1.3, dot_col);
            }
            x += spacing;
            col += 1;
        }
        y += spacing;
        row += 1;
    }

    // Floating Stylized Arrows (matching _BackgroundArrowsPattern)
    let h = rect.height();
    // 1. Blue arrow pointing right (upper left)
    paint_stylized_arrow(
        painter,
        Pos2::new(rect.left() + 34.0, rect.top() + h * 0.22),
        FRAC_PI_2,
        26.0,
        54.0,
        Color32::from_rgb(0x21, 0x96, 0xF3),
    );
    // 2. Tan/Brown arrow pointing down (upper right)
    paint_stylized_arrow(
        painter,
        Pos2::new(rect.right() - 50.0, rect.top() + h * 0.19),
        PI,
        26.0,
        56.0,
        Color32::from_rgb(0x9E, 0x7C, 0x3E),
    );
    // 3. Teal arrow pointing up (mid left)
    paint_stylized_arrow(
        painter,
        Pos2::new(rect.left() + 28.0, rect.top() + h * 0.53),
        0.0,
        26.0,
        44.0,
        Color32::from_rgb(0x38, 0x96, 0x79),
    );
    // 4. Purple arrow pointing right (lower left)
    paint_stylized_arrow(
        painter,
        Pos2::new(rect.left() + 44.0, rect.top() + h * 0.78),
        FRAC_PI_2,
        26.0,
        50.0,
        Color32::from_rgb(0x5D, 0x40, 0x99),
    );
    // 5. Tan/Gold block (lower right)
    painter.rect_filled(
        Rect::from_min_size(Pos2::new(rect.right() - 62.0, rect.top() + h * 0.74), Vec2::new(18.0, 48.0)),
        CornerRadius::same(4),
        Color32::from_rgb(0x8B, 0x6C, 0x35),
    );
}

fn paint_stylized_arrow(painter: &egui::Painter, center: Pos2, angle: f32, w: f32, h: f32, color: Color32) {
    let (sa, ca) = angle.sin_cos();
    let rot = |lx: f32, ly: f32| -> Pos2 {
        Pos2::new(center.x + lx * ca - ly * sa, center.y + lx * sa + ly * ca)
    };
    let hw = w * 0.5;
    let hh = h * 0.5;
    let neck_y = -hh + w * 0.7;
    let sw = w * 0.18;
    // Head triangle
    painter.add(Shape::convex_polygon(
        vec![rot(0.0, -hh), rot(hw, neck_y), rot(-hw, neck_y)],
        color,
        Stroke::NONE,
    ));
    // Shaft
    painter.add(Shape::convex_polygon(
        vec![rot(-sw, neck_y), rot(sw, neck_y), rot(sw, hh), rot(-sw, hh)],
        color,
        Stroke::NONE,
    ));
}

pub fn paint_icon(painter: &egui::Painter, center: Pos2, size: f32, icon: VectorIcon, color: Color32) {
    let r = size * 0.5;
    match icon {
        VectorIcon::Play => {
            let pts = vec![
                Pos2::new(center.x - r * 0.42, center.y - r * 0.62),
                Pos2::new(center.x + r * 0.66, center.y),
                Pos2::new(center.x - r * 0.42, center.y + r * 0.62),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
        }
        VectorIcon::Pause => {
            let w = r * 0.28;
            let h = r * 0.95;
            painter.rect_filled(
                Rect::from_center_size(Pos2::new(center.x - r * 0.34, center.y), Vec2::new(w, h)),
                CornerRadius::same(2),
                color,
            );
            painter.rect_filled(
                Rect::from_center_size(Pos2::new(center.x + r * 0.34, center.y), Vec2::new(w, h)),
                CornerRadius::same(2),
                color,
            );
        }
        VectorIcon::Back => {
            let s = Stroke::new((size * 0.14).max(2.0), color);
            painter.line_segment([Pos2::new(center.x + r * 0.25, center.y - r * 0.55), Pos2::new(center.x - r * 0.35, center.y)], s);
            painter.line_segment([Pos2::new(center.x - r * 0.35, center.y), Pos2::new(center.x + r * 0.25, center.y + r * 0.55)], s);
        }
        VectorIcon::Plus => {
            let s = Stroke::new((size * 0.15).max(1.8), color);
            painter.line_segment([Pos2::new(center.x - r * 0.45, center.y), Pos2::new(center.x + r * 0.45, center.y)], s);
            painter.line_segment([Pos2::new(center.x, center.y - r * 0.45), Pos2::new(center.x, center.y + r * 0.45)], s);
        }
        VectorIcon::Check => {
            let s = Stroke::new((size * 0.15).max(2.0), color);
            painter.line_segment([Pos2::new(center.x - r * 0.50, center.y + r * 0.05), Pos2::new(center.x - r * 0.12, center.y + r * 0.42)], s);
            painter.line_segment([Pos2::new(center.x - r * 0.12, center.y + r * 0.42), Pos2::new(center.x + r * 0.55, center.y - r * 0.38)], s);
        }
        VectorIcon::Settings => {
            painter.circle_stroke(center, r * 0.52, Stroke::new((size * 0.16).max(2.0), color));
            for i in 0..8 {
                let a = i as f32 * PI / 4.0;
                let p0 = Pos2::new(center.x + a.cos() * r * 0.58, center.y + a.sin() * r * 0.58);
                let p1 = Pos2::new(center.x + a.cos() * r * 0.86, center.y + a.sin() * r * 0.86);
                painter.line_segment([p0, p1], Stroke::new((size * 0.15).max(2.0), color));
            }
        }
        VectorIcon::Calendar => {
            let b = Rect::from_center_size(Pos2::new(center.x, center.y + r * 0.06), Vec2::new(size * 0.76, size * 0.68));
            painter.rect_stroke(b, CornerRadius::same(3), Stroke::new(1.8_f32, color), StrokeKind::Middle);
            painter.line_segment([Pos2::new(b.left(), b.top() + size * 0.20), Pos2::new(b.right(), b.top() + size * 0.20)], Stroke::new(1.8_f32, color));
            painter.line_segment([Pos2::new(center.x - r * 0.32, b.top() - 2.0), Pos2::new(center.x - r * 0.32, b.top() + 3.0)], Stroke::new(2.0_f32, color));
            painter.line_segment([Pos2::new(center.x + r * 0.32, b.top() - 2.0), Pos2::new(center.x + r * 0.32, b.top() + 3.0)], Stroke::new(2.0_f32, color));
        }
        VectorIcon::Coin => {
            painter.circle_filled(center, r * 0.82, color);
            painter.circle_stroke(center, r * 0.54, Stroke::new(1.5_f32, Color32::from_rgb(0xB8, 0x7A, 0x0A)));
        }
        VectorIcon::Heart | VectorIcon::HeartOutline => {
            let filled = icon == VectorIcon::Heart;
            let pts: Vec<Pos2> = (0..24)
                .map(|i| {
                    let t = (i as f32 / 24.0) * std::f32::consts::TAU;
                    let hx = 16.0 * t.sin().powi(3);
                    let hy = -(13.0 * t.cos() - 5.0 * (2.0 * t).cos() - 2.0 * (3.0 * t).cos() - (4.0 * t).cos());
                    Pos2::new(center.x + hx * (r / 17.5), center.y + hy * (r / 17.5))
                })
                .collect();
            if filled {
                painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
            } else {
                painter.add(Shape::closed_line(pts, Stroke::new(1.8_f32, color)));
            }
        }
        VectorIcon::Lightbulb => {
            let bulb_c = Pos2::new(center.x, center.y - r * 0.16);
            painter.circle_filled(bulb_c, r * 0.52, color);
            painter.rect_filled(
                Rect::from_center_size(Pos2::new(center.x, center.y + r * 0.44), Vec2::new(r * 0.52, r * 0.32)),
                CornerRadius::same(2),
                color,
            );
            painter.line_segment(
                [Pos2::new(center.x - r * 0.20, center.y + r * 0.72), Pos2::new(center.x + r * 0.20, center.y + r * 0.72)],
                Stroke::new(2.0_f32, color),
            );
        }
        VectorIcon::Grid => {
            let g = r * 0.36;
            let off = r * 0.40;
            for (dx, dy) in [(-off, -off), (off, -off), (-off, off), (off, off)] {
                painter.rect_filled(
                    Rect::from_center_size(Pos2::new(center.x + dx, center.y + dy), Vec2::splat(g * 1.4)),
                    CornerRadius::same(2),
                    color,
                );
            }
        }
        VectorIcon::Cart => {
            let s = Stroke::new(2.0_f32, color);
            painter.line_segment([Pos2::new(center.x - r * 0.75, center.y - r * 0.45), Pos2::new(center.x - r * 0.45, center.y - r * 0.45)], s);
            painter.line_segment([Pos2::new(center.x - r * 0.45, center.y - r * 0.45), Pos2::new(center.x - r * 0.25, center.y + r * 0.30)], s);
            painter.line_segment([Pos2::new(center.x - r * 0.25, center.y + r * 0.30), Pos2::new(center.x + r * 0.60, center.y + r * 0.30)], s);
            painter.line_segment([Pos2::new(center.x + r * 0.60, center.y + r * 0.30), Pos2::new(center.x + r * 0.72, center.y - r * 0.22)], s);
            painter.line_segment([Pos2::new(center.x + r * 0.72, center.y - r * 0.22), Pos2::new(center.x - r * 0.35, center.y - r * 0.22)], s);
            painter.circle_filled(Pos2::new(center.x - r * 0.15, center.y + r * 0.62), r * 0.14, color);
            painter.circle_filled(Pos2::new(center.x + r * 0.45, center.y + r * 0.62), r * 0.14, color);
        }
        VectorIcon::Palette => {
            painter.circle_stroke(center, r * 0.72, Stroke::new(2.0_f32, color));
            painter.circle_filled(Pos2::new(center.x - r * 0.28, center.y - r * 0.22), r * 0.15, Color32::from_rgb(0xFF, 0x52, 0x52));
            painter.circle_filled(Pos2::new(center.x + r * 0.22, center.y - r * 0.28), r * 0.15, Color32::from_rgb(0xFF, 0xD7, 0x40));
            painter.circle_filled(Pos2::new(center.x + r * 0.28, center.y + r * 0.22), r * 0.15, Color32::from_rgb(0x00, 0xE6, 0x76));
        }
        VectorIcon::BowArrow => {
            let s = Stroke::new(2.2_f32, color);
            painter.line_segment([Pos2::new(center.x - r * 0.60, center.y + r * 0.45), Pos2::new(center.x + r * 0.55, center.y - r * 0.45)], s);
            let pts = vec![
                Pos2::new(center.x + r * 0.70, center.y - r * 0.55),
                Pos2::new(center.x + r * 0.18, center.y - r * 0.52),
                Pos2::new(center.x + r * 0.58, center.y - r * 0.08),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
        }
        VectorIcon::VolumeOn | VectorIcon::VolumeOff => {
            let pts = vec![
                Pos2::new(center.x - r * 0.55, center.y - r * 0.24),
                Pos2::new(center.x - r * 0.20, center.y - r * 0.24),
                Pos2::new(center.x + r * 0.18, center.y - r * 0.55),
                Pos2::new(center.x + r * 0.18, center.y + r * 0.55),
                Pos2::new(center.x - r * 0.20, center.y + r * 0.24),
                Pos2::new(center.x - r * 0.55, center.y + r * 0.24),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
            if icon == VectorIcon::VolumeOn {
                painter.line_segment([Pos2::new(center.x + r * 0.42, center.y - r * 0.30), Pos2::new(center.x + r * 0.52, center.y)], Stroke::new(1.8_f32, color));
                painter.line_segment([Pos2::new(center.x + r * 0.52, center.y), Pos2::new(center.x + r * 0.42, center.y + r * 0.30)], Stroke::new(1.8_f32, color));
            } else {
                painter.line_segment([Pos2::new(center.x + r * 0.34, center.y - r * 0.28), Pos2::new(center.x + r * 0.72, center.y + r * 0.28)], Stroke::new(2.0_f32, Color32::from_rgb(0xFF, 0x6B, 0x6B)));
                painter.line_segment([Pos2::new(center.x + r * 0.72, center.y - r * 0.28), Pos2::new(center.x + r * 0.34, center.y + r * 0.28)], Stroke::new(2.0_f32, Color32::from_rgb(0xFF, 0x6B, 0x6B)));
            }
        }
        VectorIcon::Vibrate => {
            painter.rect_stroke(
                Rect::from_center_size(center, Vec2::new(r * 0.76, r * 1.25)),
                CornerRadius::same(2),
                Stroke::new(2.0_f32, color),
                StrokeKind::Middle,
            );
            let s = Stroke::new(1.8_f32, color);
            painter.line_segment([Pos2::new(center.x - r * 0.65, center.y - r * 0.38), Pos2::new(center.x - r * 0.65, center.y + r * 0.38)], s);
            painter.line_segment([Pos2::new(center.x + r * 0.65, center.y - r * 0.38), Pos2::new(center.x + r * 0.65, center.y + r * 0.38)], s);
        }
        VectorIcon::Help => {
            painter.text(
                center,
                Align2::CENTER_CENTER,
                "?",
                FontId::new(size * 0.85, FontFamily::Name("Black".into())),
                color,
            );
        }
        VectorIcon::Lock => {
            let body = Rect::from_center_size(Pos2::new(center.x, center.y + r * 0.22), Vec2::new(r * 1.0, r * 0.82));
            painter.rect_filled(body, CornerRadius::same(3), color);
            painter.circle_stroke(Pos2::new(center.x, center.y - r * 0.22), r * 0.32, Stroke::new(2.0_f32, color));
        }
        VectorIcon::Star | VectorIcon::StarOutline => {
            let mut pts = Vec::with_capacity(10);
            for i in 0..10 {
                let a = -FRAC_PI_2 + i as f32 * PI / 5.0;
                let rad = if i % 2 == 0 { r * 0.92 } else { r * 0.42 };
                pts.push(Pos2::new(center.x + a.cos() * rad, center.y + a.sin() * rad));
            }
            if icon == VectorIcon::Star {
                painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
            } else {
                painter.add(Shape::closed_line(pts, Stroke::new(1.5_f32, color)));
            }
        }
        VectorIcon::Flame => {
            let pts = vec![
                Pos2::new(center.x, center.y - r * 0.85),
                Pos2::new(center.x + r * 0.58, center.y + r * 0.15),
                Pos2::new(center.x + r * 0.30, center.y + r * 0.78),
                Pos2::new(center.x - r * 0.30, center.y + r * 0.78),
                Pos2::new(center.x - r * 0.58, center.y + r * 0.15),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
        }
        VectorIcon::Zap => {
            let pts = vec![
                Pos2::new(center.x + r * 0.15, center.y - r * 0.85),
                Pos2::new(center.x - r * 0.55, center.y + r * 0.08),
                Pos2::new(center.x + r * 0.05, center.y + r * 0.08),
                Pos2::new(center.x - r * 0.15, center.y + r * 0.85),
                Pos2::new(center.x + r * 0.55, center.y - r * 0.08),
                Pos2::new(center.x - r * 0.05, center.y - r * 0.08),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
        }
        VectorIcon::Book => {
            let b = Rect::from_center_size(center, Vec2::new(r * 1.3, r * 1.0));
            painter.rect_stroke(b, CornerRadius::same(2), Stroke::new(1.6_f32, color), StrokeKind::Middle);
            painter.line_segment([Pos2::new(center.x, b.top()), Pos2::new(center.x, b.bottom())], Stroke::new(1.4_f32, color));
        }
        VectorIcon::Hourglass => {
            let s = Stroke::new(1.8_f32, color);
            painter.line_segment([Pos2::new(center.x - r * 0.5, center.y - r * 0.65), Pos2::new(center.x + r * 0.5, center.y - r * 0.65)], s);
            painter.line_segment([Pos2::new(center.x - r * 0.5, center.y + r * 0.65), Pos2::new(center.x + r * 0.5, center.y + r * 0.65)], s);
            painter.line_segment([Pos2::new(center.x - r * 0.42, center.y - r * 0.65), Pos2::new(center.x + r * 0.42, center.y + r * 0.65)], s);
            painter.line_segment([Pos2::new(center.x + r * 0.42, center.y - r * 0.65), Pos2::new(center.x - r * 0.42, center.y + r * 0.65)], s);
        }
        VectorIcon::Refresh => {
            painter.circle_stroke(center, r * 0.60, Stroke::new(2.2_f32, color));
        }
        VectorIcon::Home => {
            let pts = vec![
                Pos2::new(center.x, center.y - r * 0.72),
                Pos2::new(center.x + r * 0.75, center.y),
                Pos2::new(center.x - r * 0.75, center.y),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
            painter.rect_filled(Rect::from_center_size(Pos2::new(center.x, center.y + r * 0.36), Vec2::new(r * 0.95, r * 0.70)), CornerRadius::ZERO, color);
        }
        VectorIcon::Shield => {
            let pts = vec![
                Pos2::new(center.x - r * 0.65, center.y - r * 0.68),
                Pos2::new(center.x + r * 0.65, center.y - r * 0.68),
                Pos2::new(center.x + r * 0.65, center.y + r * 0.08),
                Pos2::new(center.x, center.y + r * 0.80),
                Pos2::new(center.x - r * 0.65, center.y + r * 0.08),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
        }
        VectorIcon::NavArrow => {
            let pts = vec![
                Pos2::new(center.x + r * 0.70, center.y),
                Pos2::new(center.x - r * 0.55, center.y - r * 0.60),
                Pos2::new(center.x - r * 0.25, center.y),
                Pos2::new(center.x - r * 0.55, center.y + r * 0.60),
            ];
            painter.add(Shape::convex_polygon(pts, color, Stroke::NONE));
        }
        VectorIcon::Party | VectorIcon::Trophy => {
            painter.circle_filled(center, r * 0.68, color);
            painter.circle_filled(Pos2::new(center.x - r * 0.65, center.y - r * 0.55), r * 0.2, Color32::from_rgb(0xFF, 0xD4, 0x5E));
            painter.circle_filled(Pos2::new(center.x + r * 0.65, center.y - r * 0.55), r * 0.2, Color32::from_rgb(0x00, 0xE5, 0xFF));
        }
    }
}

pub fn purple_circle_button(
    ui: &mut Ui,
    size: f32,
    icon: VectorIcon,
    badge: Option<u32>,
    pulse_dot: Option<f32>,
) -> Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(size), Sense::click());
    let p = ui.painter();
    let center = rect.center();
    let r = size * 0.5;

    // Drop shadow
    p.circle_filled(Pos2::new(center.x, center.y + 3.0), r, Color32::from_rgba_unmultiplied(0x56, 0x15, 0xB3, 140));
    // Gradient approximation (bottom dark purple + top highlight)
    p.circle_filled(center, r, Color32::from_rgb(0x6C, 0x28, 0xC7));
    p.circle_filled(Pos2::new(center.x - r * 0.12, center.y - r * 0.14), r * 0.85, Color32::from_rgb(0x8F, 0x46, 0xE8));
    // White ring
    p.circle_stroke(center, r - 0.9, Stroke::new(1.8_f32, Color32::from_rgba_unmultiplied(255, 255, 255, 204)));
    paint_icon(p, center, size * 0.48, icon, Color32::WHITE);

    if let Some(count) = badge {
        let bc = Pos2::new(rect.right() - 4.0, rect.top() + 5.0);
        p.circle_filled(bc, 9.5, Color32::from_rgb(0xFF, 0x33, 0x66));
        p.text(
            bc,
            Align2::CENTER_CENTER,
            format!("{}", count),
            FontId::new(10.0, FontFamily::Name("Black".into())),
            Color32::WHITE,
        );
    }

    if let Some(pulse) = pulse_dot {
        let dc = Pos2::new(rect.right() - 4.0, rect.top() + 5.0);
        let scale = 0.8 + pulse * 0.35;
        p.circle_filled(dc, 5.5 * scale, Color32::from_rgb(0xFF, 0x49, 0x6B));
        p.circle_stroke(dc, 5.5 * scale, Stroke::new(1.5_f32, Color32::WHITE));
    }
    resp
}

pub fn resource_pill(
    ui: &mut Ui,
    icon: VectorIcon,
    icon_color: Color32,
    value: &str,
    border_color: Color32,
    value_color: Color32,
) -> Response {
    let text_w = (value.len() as f32 * 8.2).max(24.0);
    let total_w = 8.0 + 18.0 + 6.0 + text_w + 6.0 + 24.0 + 4.0;
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(total_w, 34.0), Sense::click());
    let p = ui.painter();

    p.rect_filled(rect.translate(Vec2::new(0.0, 2.0)), CornerRadius::same(17), Color32::from_rgba_unmultiplied(0, 0, 0, 90));
    p.rect_filled(rect, CornerRadius::same(17), Color32::from_rgb(0x1B, 0x0B, 0x33));
    p.rect_stroke(rect, CornerRadius::same(17), Stroke::new(1.5_f32, border_color), StrokeKind::Middle);

    paint_icon(p, Pos2::new(rect.left() + 17.0, rect.center().y), 16.0, icon, icon_color);
    p.text(
        Pos2::new(rect.left() + 30.0, rect.center().y),
        Align2::LEFT_CENTER,
        value,
        FontId::new(13.0, FontFamily::Name("Black".into())),
        value_color,
    );

    let plus_c = Pos2::new(rect.right() - 15.0, rect.center().y);
    p.circle_filled(plus_c, 12.0, Color32::from_rgb(0x00, 0xBF, 0xA5));
    paint_icon(p, plus_c, 14.0, VectorIcon::Plus, Color32::WHITE);
    resp
}

pub fn paint_ribbon_header(
    ui: &mut Ui,
    title: &str,
    banner_w: f32,
    height: f32,
    font_size: f32,
    top_col: Color32,
    bot_col: Color32,
    tail_col: Color32,
) {
    let tail_w = 26.0;
    let tail_off = 6.0;
    let total_w = banner_w + tail_w * 2.0;
    let total_h = height + tail_off + 2.0;
    let (rect, _) = ui.allocate_exact_size(Vec2::new(total_w, total_h), Sense::hover());
    let p = ui.painter();

    let gold_light = Color32::from_rgb(0xFF, 0xD1, 0x5C);
    let gold_dark = Color32::from_rgb(0xC9, 0x98, 0x24);
    let fold_col = Color32::from_rgb(0x24, 0x0A, 0x48);

    let banner = Rect::from_min_size(Pos2::new(rect.left() + tail_w, rect.top()), Vec2::new(banner_w, height));

    // Left notched tail
    let lt_top = rect.top() + tail_off;
    let lt_pts = vec![
        Pos2::new(rect.left(), lt_top),
        Pos2::new(banner.left() + 6.0, lt_top),
        Pos2::new(banner.left() + 6.0, lt_top + height),
        Pos2::new(rect.left(), lt_top + height),
        Pos2::new(rect.left() + 10.0, lt_top + height * 0.5),
    ];
    p.add(Shape::convex_polygon(lt_pts, tail_col, Stroke::NONE));
    p.line_segment([Pos2::new(rect.left(), lt_top + 1.0), Pos2::new(banner.left(), lt_top + 1.0)], Stroke::new(2.2_f32, gold_light));
    p.line_segment([Pos2::new(rect.left(), lt_top + height - 1.0), Pos2::new(banner.left(), lt_top + height - 1.0)], Stroke::new(2.2_f32, gold_dark));
    p.add(Shape::convex_polygon(
        vec![
            Pos2::new(banner.left(), lt_top),
            Pos2::new(banner.left() + 6.0, lt_top),
            Pos2::new(banner.left(), banner.bottom()),
        ],
        fold_col,
        Stroke::NONE,
    ));

    // Right notched tail
    let rt_pts = vec![
        Pos2::new(banner.right() - 6.0, lt_top),
        Pos2::new(rect.right(), lt_top),
        Pos2::new(rect.right() - 10.0, lt_top + height * 0.5),
        Pos2::new(rect.right(), lt_top + height),
        Pos2::new(banner.right() - 6.0, lt_top + height),
    ];
    p.add(Shape::convex_polygon(rt_pts, tail_col, Stroke::NONE));
    p.line_segment([Pos2::new(banner.right(), lt_top + 1.0), Pos2::new(rect.right(), lt_top + 1.0)], Stroke::new(2.2_f32, gold_light));
    p.line_segment([Pos2::new(banner.right(), lt_top + height - 1.0), Pos2::new(rect.right(), lt_top + height - 1.0)], Stroke::new(2.2_f32, gold_dark));
    p.add(Shape::convex_polygon(
        vec![
            Pos2::new(banner.right() - 6.0, lt_top),
            Pos2::new(banner.right(), lt_top),
            Pos2::new(banner.right(), banner.bottom()),
        ],
        fold_col,
        Stroke::NONE,
    ));

    // Main banner drop shadow + gradient + gold borders
    p.rect_filled(banner.translate(Vec2::new(0.0, 4.0)), CornerRadius::same(2), Color32::from_rgba_unmultiplied(0, 0, 0, 115));
    paint_vertical_gradient(p, banner, top_col, lerp_color(top_col, bot_col, 0.5), bot_col);
    p.line_segment([banner.left_top(), banner.right_top()], Stroke::new(2.4_f32, gold_light));
    p.line_segment([banner.left_bottom(), banner.right_bottom()], Stroke::new(2.4_f32, gold_dark));

    p.text(
        Pos2::new(banner.center().x, banner.center().y + 1.5),
        Align2::CENTER_CENTER,
        title,
        FontId::new(font_size, FontFamily::Name("Black".into())),
        Color32::from_rgba_unmultiplied(0, 0, 0, 150),
    );
    p.text(
        banner.center(),
        Align2::CENTER_CENTER,
        title,
        FontId::new(font_size, FontFamily::Name("Black".into())),
        Color32::WHITE,
    );
}

pub fn play_now_button(ui: &mut Ui, width: f32, current_level: u64) -> Response {
    let h = 60.0;
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(width, h + 5.0), Sense::click());
    let p = ui.painter();
    let btn_rect = Rect::from_min_size(rect.min, Vec2::new(width, h));

    // Glow + 3D bottom lip
    p.rect_filled(btn_rect.translate(Vec2::new(0.0, 5.0)), CornerRadius::same(16), Color32::from_rgb(0x15, 0x73, 0x3C));
    paint_rounded_gradient(
        p,
        btn_rect,
        16.0,
        Color32::from_rgb(0x2E, 0xD5, 0x73),
        Color32::from_rgb(0x1E, 0x9C, 0x52),
    );
    p.rect_stroke(btn_rect, CornerRadius::same(16), Stroke::new(2.2_f32, Color32::from_rgb(0x68, 0xEE, 0x9F)), StrokeKind::Middle);

    // Left LVL N badge
    let lvl_txt = format!("LVL {}", current_level);
    let badge_w = (lvl_txt.len() as f32 * 8.0 + 18.0).max(56.0);
    let badge = Rect::from_min_size(Pos2::new(btn_rect.left() + 8.0, btn_rect.center().y - 15.0), Vec2::new(badge_w, 30.0));
    p.rect_filled(badge, CornerRadius::same(10), Color32::from_rgb(0x13, 0x66, 0x36));
    p.text(
        badge.center(),
        Align2::CENTER_CENTER,
        lvl_txt,
        FontId::new(12.0, FontFamily::Name("Black".into())),
        Color32::from_rgb(0xD4, 0xFF, 0xE2),
    );

    // Center PLAY NOW + gold triangle
    p.text(
        Pos2::new(btn_rect.center().x - 10.0, btn_rect.center().y),
        Align2::CENTER_CENTER,
        "PLAY NOW",
        FontId::new(19.0, FontFamily::Name("Black".into())),
        Color32::WHITE,
    );
    paint_icon(
        p,
        Pos2::new(btn_rect.center().x + 56.0, btn_rect.center().y),
        18.0,
        VectorIcon::Play,
        Color32::from_rgb(0xFF, 0xD4, 0x5E),
    );

    // Right dark-green circle with white play triangle
    let rc = Pos2::new(btn_rect.right() - 26.0, btn_rect.center().y);
    p.circle_filled(rc, 18.0, Color32::from_rgb(0x13, 0x66, 0x36));
    paint_icon(p, rc, 16.0, VectorIcon::Play, Color32::WHITE);

    resp
}

#[allow(clippy::too_many_arguments)]
pub fn action_game_button(
    ui: &mut Ui,
    width: f32,
    label: &str,
    left_icon: VectorIcon,
    right_icon: VectorIcon,
    top_col: Color32,
    bot_col: Color32,
    shadow_col: Color32,
    text_col: Color32,
) -> Response {
    let h = 50.0;
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(width, h + 4.0), Sense::click());
    let p = ui.painter();
    let btn = Rect::from_min_size(rect.min, Vec2::new(width, h));

    p.rect_filled(btn.translate(Vec2::new(0.0, 4.0)), CornerRadius::same(16), shadow_col);
    paint_rounded_gradient(p, btn, 16.0, top_col, bot_col);
    p.rect_stroke(btn, CornerRadius::same(16), Stroke::new(1.5_f32, Color32::from_rgba_unmultiplied(255, 255, 255, 64)), StrokeKind::Middle);

    let text_w = label.len() as f32 * 9.5;
    let cx = btn.center().x;
    let cy = btn.center().y;
    paint_icon(p, Pos2::new(cx - text_w * 0.5 - 16.0, cy), 17.0, left_icon, text_col);
    p.text(
        Pos2::new(cx, cy),
        Align2::CENTER_CENTER,
        label,
        FontId::new(15.5, FontFamily::Name("Black".into())),
        text_col,
    );
    paint_icon(p, Pos2::new(cx + text_w * 0.5 + 16.0, cy), 17.0, right_icon, text_col);
    resp
}

pub fn purple_pill_button(ui: &mut Ui, width: f32, height: f32, label: &str) -> Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(width, height), Sense::click());
    let p = ui.painter();
    p.rect_filled(rect.translate(Vec2::new(0.0, 3.0)), CornerRadius::same((height * 0.5) as u8), Color32::from_rgba_unmultiplied(0x70, 0x20, 0xCA, 120));
    paint_rounded_gradient(
        p,
        rect,
        height * 0.5,
        Color32::from_rgb(0x9E, 0x54, 0xFF),
        Color32::from_rgb(0x70, 0x20, 0xCA),
    );
    p.text(
        rect.center(),
        Align2::CENTER_CENTER,
        label,
        FontId::new(16.0, FontFamily::Name("Black".into())),
        Color32::WHITE,
    );
    resp
}

pub fn purple_switch(ui: &mut Ui, val: &mut bool) -> bool {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(48.0, 28.0), Sense::click());
    if resp.clicked() {
        *val = !*val;
    }
    let p = ui.painter();
    let track_col = if *val {
        Color32::from_rgb(0x7E, 0x38, 0xE6)
    } else {
        Color32::from_rgb(0xE8, 0xE0, 0xF0)
    };
    p.rect_filled(rect, CornerRadius::same(14), track_col);
    let thumb_x = if *val { rect.right() - 14.0 } else { rect.left() + 14.0 };
    p.circle_filled(Pos2::new(thumb_x, rect.center().y), 11.0, Color32::WHITE);
    resp.clicked()
}

pub fn wavy_progress_bar(ui: &mut Ui, width: f32, height: f32, progress: f32, phase: f32) {
    let (rect, _) = ui.allocate_exact_size(Vec2::new(width, height), Sense::hover());
    let p = ui.painter();
    let r = (height * 0.5) as u8;
    p.rect_filled(rect, CornerRadius::same(r), Color32::from_rgba_unmultiplied(0x3D, 0x28, 0x80, 102));
    if progress <= 0.001 {
        return;
    }
    let fill_w = (rect.width() * progress.clamp(0.0, 1.0)).max(height * 0.6);
    let amp = height * 0.14 * (1.0 - progress.clamp(0.0, 1.0));
    let wave_x = (phase * std::f32::consts::TAU).sin() * amp;
    let fill_rect = Rect::from_min_size(rect.min, Vec2::new((fill_w + wave_x).clamp(4.0, rect.width()), height));
    p.rect_filled(fill_rect, CornerRadius::same(r), Color32::from_rgb(0x7B, 0x2F, 0xBE));
}

#[allow(clippy::too_many_arguments)]
pub fn cream_ribbon_modal(
    ctx: &egui::Context,
    title: &str,
    banner_w: f32,
    rib_top: Color32,
    rib_bot: Color32,
    tail_col: Color32,
    add_contents: impl FnOnce(&mut Ui),
) {
    egui::Area::new(egui::Id::new("modal_backdrop"))
        .fixed_pos(Pos2::ZERO)
        .show(ctx, |ui| {
            ui.painter().rect_filled(ctx.screen_rect(), CornerRadius::ZERO, Color32::from_rgba_unmultiplied(0, 0, 0, 215));
        });

    let max_w = (ctx.screen_rect().width() - 36.0).min(350.0);
    egui::Window::new(title)
        .title_bar(false)
        .collapsible(false)
        .resizable(false)
        .anchor(Align2::CENTER_CENTER, Vec2::ZERO)
        .fixed_size(Vec2::new(max_w, 0.0))
        .frame(egui::Frame::NONE)
        .show(ctx, |ui| {
            ui.vertical_centered(|ui| {
                // Cream card pushed down by 22dp so ribbon overlaps top edge
                ui.add_space(22.0);
                egui::Frame::NONE
                    .fill(Color32::from_rgb(0xFF, 0xF9, 0xEE))
                    .corner_radius(CornerRadius::same(28))
                    .inner_margin(egui::Margin { left: 16, right: 16, top: 34, bottom: 18 })
                    .show(ui, |ui| {
                        ui.with_layout(Layout::top_down(Align::Min), |ui| {
                            add_contents(ui);
                        });
                    });
            });

            // Paint RibbonHeader overlapping the top of the card
            let card_rect = ui.min_rect();
            let ribbon_rect = Rect::from_center_size(
                Pos2::new(card_rect.center().x, card_rect.top() + 24.0),
                Vec2::new(banner_w + 52.0, 50.0),
            );
            let mut rib_ui = ui.new_child(egui::UiBuilder::new().max_rect(ribbon_rect));
            rib_ui.vertical_centered(|ui| {
                paint_ribbon_header(ui, title, banner_w, 44.0, 17.5, rib_top, rib_bot, tail_col);
            });
        });
}
