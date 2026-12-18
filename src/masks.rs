use crate::model::{boss_cycle_count, god_cycle_count, level_type_for, LevelType, MaskShape};
use crate::rng::Rng;
use std::f64::consts::PI;

pub const BOSS_SHAPES: &[MaskShape] = &[
    MaskShape::Cat,
    MaskShape::Dog,
    MaskShape::Frog,
    MaskShape::Fox,
    MaskShape::Tiger,
    MaskShape::Panda,
    MaskShape::Fish,
    MaskShape::Butterfly,
    MaskShape::House,
    MaskShape::Crown,
    MaskShape::Saturn,
    MaskShape::Trapezoid,
    MaskShape::Parallelogram,
    MaskShape::Pentagon,
    MaskShape::Octagon,
    MaskShape::Gear,
    MaskShape::Star4,
    MaskShape::Shield,
    MaskShape::Castle,
];

pub const GOD_SHAPES: &[MaskShape] = &[
    MaskShape::Heart,
    MaskShape::Star,
    MaskShape::Diamond,
    MaskShape::Hexagon,
    MaskShape::Blob,
    MaskShape::Circle,
    MaskShape::Flower,
    MaskShape::GiftBox,
    MaskShape::Shield,
    MaskShape::Rocket,
    MaskShape::Sun,
    MaskShape::Cloud,
    MaskShape::Gem,
    MaskShape::Snowflake,
    MaskShape::TeddyBear,
    MaskShape::Globe,
    MaskShape::Cat,
    MaskShape::Crown,
    MaskShape::Castle,
];

#[inline]
fn set_cell(mask: &mut [bool], side: usize, r: usize, c: usize) {
    if r < side && c < side {
        mask[r * side + c] = true;
    }
}

pub fn square_mask(side: usize) -> Vec<bool> {
    vec![true; side * side]
}

pub fn long_rectangle_mask(side: usize) -> Vec<bool> {
    let mut mask = vec![false; side * side];
    let active_cols = ((side as f64 * 13.0 / 19.0).round() as usize).clamp(1, side);
    let col_margin = ((side - active_cols) / 2).min(side / 2);
    for r in 0..side {
        for c in col_margin..(col_margin + active_cols).min(side) {
            mask[r * side + c] = true;
        }
    }
    mask
}

fn ellipse(mask: &mut [bool], side: usize, cx: f64, cy: f64, rx: f64, ry: f64) {
    for r in 0..side {
        for c in 0..side {
            let dx = (c as f64 + 0.5 - cx) / rx;
            let dy = (r as f64 + 0.5 - cy) / ry;
            if dx * dx + dy * dy <= 1.0 {
                mask[r * side + c] = true;
            }
        }
    }
}

fn rect(mask: &mut [bool], side: usize, x1: f64, y1: f64, x2: f64, y2: f64) {
    for r in 0..side {
        for c in 0..side {
            let px = c as f64 + 0.5;
            let py = r as f64 + 0.5;
            if px >= x1 && px <= x2 && py >= y1 && py <= y2 {
                mask[r * side + c] = true;
            }
        }
    }
}

#[inline]
fn cross(px: f64, py: f64, ax: f64, ay: f64, bx: f64, by: f64) -> f64 {
    (px - bx) * (ay - by) - (ax - bx) * (py - by)
}

fn triangle(
    mask: &mut [bool],
    side: usize,
    ax: f64,
    ay: f64,
    bx: f64,
    by: f64,
    cx: f64,
    cy: f64,
) {
    for r in 0..side {
        for c in 0..side {
            let px = c as f64 + 0.5;
            let py = r as f64 + 0.5;
            let d1 = cross(px, py, ax, ay, bx, by);
            let d2 = cross(px, py, bx, by, cx, cy);
            let d3 = cross(px, py, cx, cy, ax, ay);
            let has_neg = d1 < 0.0 || d2 < 0.0 || d3 < 0.0;
            let has_pos = d1 > 0.0 || d2 > 0.0 || d3 > 0.0;
            if !(has_neg && has_pos) {
                mask[r * side + c] = true;
            }
        }
    }
}

fn point_in_polygon(px: f64, py: f64, verts: &[(f64, f64)]) -> bool {
    let mut inside = false;
    let n = verts.len();
    let mut j = n - 1;
    for i in 0..n {
        let (xi, yi) = verts[i];
        let (xj, yj) = verts[j];
        if ((yi > py) != (yj > py)) && (px < (xj - xi) * (py - yi) / (yj - yi) + xi) {
            inside = !inside;
        }
        j = i;
    }
    inside
}

fn polygon(mask: &mut [bool], side: usize, verts: &[(f64, f64)]) {
    for r in 0..side {
        for c in 0..side {
            let px = c as f64 + 0.5;
            let py = r as f64 + 0.5;
            if point_in_polygon(px, py, verts) {
                mask[r * side + c] = true;
            }
        }
    }
}

fn clean(mask: Vec<bool>, side: usize) -> Vec<bool> {
    let n = side * side;
    let mut visited = vec![false; n];
    let mut best_region: Vec<usize> = Vec::new();
    let mut stack: Vec<usize> = Vec::with_capacity(256);

    for i in 0..n {
        if !mask[i] || visited[i] {
            continue;
        }
        let mut region = Vec::new();
        stack.push(i);
        visited[i] = true;
        while let Some(cur) = stack.pop() {
            region.push(cur);
            let r = cur / side;
            let c = cur % side;
            if r > 0 {
                let nb = (r - 1) * side + c;
                if mask[nb] && !visited[nb] {
                    visited[nb] = true;
                    stack.push(nb);
                }
            }
            if r + 1 < side {
                let nb = (r + 1) * side + c;
                if mask[nb] && !visited[nb] {
                    visited[nb] = true;
                    stack.push(nb);
                }
            }
            if c > 0 {
                let nb = r * side + (c - 1);
                if mask[nb] && !visited[nb] {
                    visited[nb] = true;
                    stack.push(nb);
                }
            }
            if c + 1 < side {
                let nb = r * side + (c + 1);
                if mask[nb] && !visited[nb] {
                    visited[nb] = true;
                    stack.push(nb);
                }
            }
        }
        if region.len() > best_region.len() {
            best_region = region;
        }
    }

    if best_region.is_empty() {
        return mask;
    }
    let mut out = vec![false; n];
    for idx in best_region {
        out[idx] = true;
    }
    out
}

pub fn shape_mask(shape: MaskShape, side: usize, rng: &mut Rng) -> Vec<bool> {
    let s = side as f64;
    let mut mask = vec![false; side * side];
    match shape {
        MaskShape::Square => return square_mask(side),
        MaskShape::LongRectangle => return long_rectangle_mask(side),
        MaskShape::Circle | MaskShape::Globe => {
            ellipse(&mut mask, side, s / 2.0, s / 2.0, s / 2.0 - 0.4, s / 2.0 - 0.4);
        }
        MaskShape::Heart => {
            for r in 0..side {
                for c in 0..side {
                    let x = (c as f64 + 0.5) / s * 2.0 - 1.0;
                    let y = -(((r as f64 + 0.5) / s) * 2.0 - 1.0) * 0.92 + 0.04;
                    let t = x * x + y * y - 1.0;
                    let v = t * t * t - x * x * y * y * y;
                    if v <= 0.0 {
                        set_cell(&mut mask, side, r, c);
                    }
                }
            }
        }
        MaskShape::Star => star_fill(&mut mask, side, 5),
        MaskShape::Star4 => star_fill(&mut mask, side, 4),
        MaskShape::Diamond => {
            let (cx, cy, r) = (s / 2.0, s / 2.0, s / 2.0 - 0.3);
            for row in 0..side {
                for col in 0..side {
                    if (col as f64 + 0.5 - cx).abs() + (row as f64 + 0.5 - cy).abs() <= r + 0.55 {
                        set_cell(&mut mask, side, row, col);
                    }
                }
            }
        }
        MaskShape::Hexagon => {
            let (cx, cy, r) = (s / 2.0, s / 2.0, s / 2.0 - 0.5);
            for row in 0..side {
                for col in 0..side {
                    let dx = (col as f64 + 0.5 - cx).abs();
                    let dy = (row as f64 + 0.5 - cy).abs();
                    if dx <= r && dy <= r * 0.866 && dx + dy * 1.155 <= r * 2.0 {
                        set_cell(&mut mask, side, row, col);
                    }
                }
            }
        }
        MaskShape::Blob => {
            let (cx, cy, base_r) = (s / 2.0, s / 2.0, s / 2.0 - 0.8);
            let a1 = 0.12 + rng.gen_f64() * 0.08;
            let a2 = 0.07 + rng.gen_f64() * 0.06;
            let phi1 = rng.gen_f64() * 2.0 * PI;
            let phi2 = rng.gen_f64() * 2.0 * PI;
            let f1 = (rng.gen_range(3) + 2) as f64;
            let f2 = (rng.gen_range(4) + 5) as f64;
            for r in 0..side {
                for c in 0..side {
                    let dx = c as f64 + 0.5 - cx;
                    let dy = r as f64 + 0.5 - cy;
                    let angle = dy.atan2(dx);
                    let dist = (dx * dx + dy * dy).sqrt();
                    let limit = base_r * (1.0 + a1 * (f1 * angle + phi1).sin() + a2 * (f2 * angle + phi2).sin());
                    if dist <= limit {
                        set_cell(&mut mask, side, r, c);
                    }
                }
            }
        }
        MaskShape::Cat => {
            ellipse(&mut mask, side, s * 0.5, s * 0.56, s * 0.42, s * 0.40);
            triangle(&mut mask, side, s * 0.18, s * 0.28, s * 0.38, s * 0.28, s * 0.27, s * 0.05);
            triangle(&mut mask, side, s * 0.62, s * 0.28, s * 0.82, s * 0.28, s * 0.73, s * 0.05);
        }
        MaskShape::Dog => {
            ellipse(&mut mask, side, s * 0.5, s * 0.48, s * 0.37, s * 0.36);
            ellipse(&mut mask, side, s * 0.18, s * 0.55, s * 0.14, s * 0.26);
            ellipse(&mut mask, side, s * 0.82, s * 0.55, s * 0.14, s * 0.26);
            ellipse(&mut mask, side, s * 0.5, s * 0.74, s * 0.18, s * 0.11);
        }
        MaskShape::Frog => {
            ellipse(&mut mask, side, s * 0.5, s * 0.60, s * 0.44, s * 0.34);
            ellipse(&mut mask, side, s * 0.28, s * 0.28, s * 0.13, s * 0.12);
            ellipse(&mut mask, side, s * 0.72, s * 0.28, s * 0.13, s * 0.12);
            ellipse(&mut mask, side, s * 0.18, s * 0.82, s * 0.16, s * 0.12);
            ellipse(&mut mask, side, s * 0.82, s * 0.82, s * 0.16, s * 0.12);
        }
        MaskShape::Fox => {
            ellipse(&mut mask, side, s * 0.5, s * 0.55, s * 0.34, s * 0.38);
            triangle(&mut mask, side, s * 0.10, s * 0.42, s * 0.38, s * 0.30, s * 0.22, s * 0.04);
            triangle(&mut mask, side, s * 0.62, s * 0.30, s * 0.90, s * 0.42, s * 0.78, s * 0.04);
            ellipse(&mut mask, side, s * 0.5, s * 0.76, s * 0.14, s * 0.10);
        }
        MaskShape::Tiger => {
            ellipse(&mut mask, side, s * 0.5, s * 0.54, s * 0.44, s * 0.40);
            ellipse(&mut mask, side, s * 0.22, s * 0.20, s * 0.11, s * 0.10);
            ellipse(&mut mask, side, s * 0.78, s * 0.20, s * 0.11, s * 0.10);
        }
        MaskShape::Panda => {
            ellipse(&mut mask, side, s * 0.5, s * 0.54, s * 0.40, s * 0.40);
            ellipse(&mut mask, side, s * 0.26, s * 0.16, s * 0.14, s * 0.13);
            ellipse(&mut mask, side, s * 0.74, s * 0.16, s * 0.14, s * 0.13);
        }
        MaskShape::Fish => {
            ellipse(&mut mask, side, s * 0.42, s * 0.5, s * 0.38, s * 0.24);
            triangle(&mut mask, side, s * 0.78, s * 0.32, s * 0.98, s * 0.18, s * 0.88, s * 0.50);
            triangle(&mut mask, side, s * 0.78, s * 0.68, s * 0.98, s * 0.82, s * 0.88, s * 0.50);
        }
        MaskShape::Bird => {
            ellipse(&mut mask, side, s * 0.5, s * 0.52, s * 0.26, s * 0.20);
            ellipse(&mut mask, side, s * 0.21, s * 0.48, s * 0.24, s * 0.14);
            ellipse(&mut mask, side, s * 0.79, s * 0.48, s * 0.24, s * 0.14);
            triangle(&mut mask, side, s * 0.38, s * 0.70, s * 0.62, s * 0.70, s * 0.50, s * 0.90);
            ellipse(&mut mask, side, s * 0.50, s * 0.31, s * 0.12, s * 0.12);
        }
        MaskShape::Butterfly => {
            ellipse(&mut mask, side, s * 0.26, s * 0.33, s * 0.24, s * 0.28);
            ellipse(&mut mask, side, s * 0.74, s * 0.33, s * 0.24, s * 0.28);
            ellipse(&mut mask, side, s * 0.28, s * 0.67, s * 0.20, s * 0.22);
            ellipse(&mut mask, side, s * 0.72, s * 0.67, s * 0.20, s * 0.22);
            ellipse(&mut mask, side, s * 0.50, s * 0.50, s * 0.055, s * 0.40);
        }
        MaskShape::Guitar => {
            ellipse(&mut mask, side, s * 0.5, s * 0.70, s * 0.30, s * 0.25);
            ellipse(&mut mask, side, s * 0.5, s * 0.40, s * 0.24, s * 0.20);
            rect(&mut mask, side, s * 0.43, s * 0.04, s * 0.57, s * 0.24);
            rect(&mut mask, side, s * 0.38, s * 0.56, s * 0.62, s * 0.66);
        }
        MaskShape::Tree => {
            ellipse(&mut mask, side, s * 0.5, s * 0.38, s * 0.36, s * 0.34);
            rect(&mut mask, side, s * 0.42, s * 0.68, s * 0.58, s * 0.94);
        }
        MaskShape::House => {
            rect(&mut mask, side, s * 0.10, s * 0.44, s * 0.90, s * 0.92);
            triangle(&mut mask, side, s * 0.0, s * 0.44, s * 1.0, s * 0.44, s * 0.5, s * 0.06);
        }
        MaskShape::Crown => {
            rect(&mut mask, side, s * 0.08, s * 0.58, s * 0.92, s * 0.90);
            triangle(&mut mask, side, s * 0.08, s * 0.58, s * 0.28, s * 0.58, s * 0.18, s * 0.10);
            triangle(&mut mask, side, s * 0.36, s * 0.58, s * 0.64, s * 0.58, s * 0.50, s * 0.04);
            triangle(&mut mask, side, s * 0.72, s * 0.58, s * 0.92, s * 0.58, s * 0.82, s * 0.10);
        }
        MaskShape::Saturn => {
            ellipse(&mut mask, side, s * 0.5, s * 0.5, s * 0.38, s * 0.38);
            ellipse(&mut mask, side, s * 0.5, s * 0.5, s * 0.48, s * 0.16);
        }
        MaskShape::Castle => {
            rect(&mut mask, side, s * 0.08, s * 0.35, s * 0.92, s * 0.94);
            rect(&mut mask, side, s * 0.08, s * 0.12, s * 0.30, s * 0.35);
            rect(&mut mask, side, s * 0.70, s * 0.12, s * 0.92, s * 0.35);
            rect(&mut mask, side, s * 0.38, s * 0.08, s * 0.62, s * 0.35);
        }
        MaskShape::Plus => {
            rect(&mut mask, side, s * 0.35, s * 0.05, s * 0.65, s * 0.95);
            rect(&mut mask, side, s * 0.05, s * 0.35, s * 0.95, s * 0.65);
        }
        MaskShape::TShape => {
            rect(&mut mask, side, s * 0.08, s * 0.08, s * 0.92, s * 0.36);
            rect(&mut mask, side, s * 0.40, s * 0.36, s * 0.60, s * 0.92);
        }
        MaskShape::LShape => {
            rect(&mut mask, side, s * 0.15, s * 0.08, s * 0.45, s * 0.92);
            rect(&mut mask, side, s * 0.15, s * 0.72, s * 0.85, s * 0.92);
        }
        MaskShape::HShape => {
            rect(&mut mask, side, s * 0.08, s * 0.08, s * 0.38, s * 0.92);
            rect(&mut mask, side, s * 0.62, s * 0.08, s * 0.92, s * 0.92);
            rect(&mut mask, side, s * 0.38, s * 0.40, s * 0.62, s * 0.60);
        }
        MaskShape::UShape => {
            rect(&mut mask, side, s * 0.08, s * 0.08, s * 0.38, s * 0.92);
            rect(&mut mask, side, s * 0.62, s * 0.08, s * 0.92, s * 0.92);
            rect(&mut mask, side, s * 0.08, s * 0.72, s * 0.92, s * 0.92);
        }
        MaskShape::ZShape => {
            rect(&mut mask, side, s * 0.08, s * 0.08, s * 0.92, s * 0.32);
            rect(&mut mask, side, s * 0.08, s * 0.68, s * 0.92, s * 0.92);
            triangle(&mut mask, side, s * 0.08, s * 0.32, s * 0.92, s * 0.32, s * 0.08, s * 0.68);
        }
        MaskShape::XCross => {
            triangle(&mut mask, side, s * 0.00, s * 0.13, s * 0.13, s * 0.00, s * 1.00, s * 0.87);
            triangle(&mut mask, side, s * 0.87, s * 1.00, s * 1.00, s * 0.87, s * 0.13, s * 0.00);
            triangle(&mut mask, side, s * 0.87, s * 0.00, s * 1.00, s * 0.13, s * 0.13, s * 1.00);
            triangle(&mut mask, side, s * 0.00, s * 0.87, s * 0.13, s * 1.00, s * 1.00, s * 0.13);
        }
        MaskShape::ArrowUp => {
            triangle(&mut mask, side, s * 0.08, s * 0.52, s * 0.92, s * 0.52, s * 0.50, s * 0.06);
            rect(&mut mask, side, s * 0.36, s * 0.52, s * 0.64, s * 0.94);
        }
        MaskShape::ArrowRight => {
            triangle(&mut mask, side, s * 0.48, s * 0.08, s * 0.48, s * 0.92, s * 0.94, s * 0.50);
            rect(&mut mask, side, s * 0.06, s * 0.36, s * 0.48, s * 0.64);
        }
        MaskShape::Chevron => {
            triangle(&mut mask, side, s * 0.00, s * 0.30, s * 0.50, s * 0.80, s * 0.50, s * 0.50);
            triangle(&mut mask, side, s * 0.50, s * 0.50, s * 0.50, s * 0.80, s * 1.00, s * 0.30);
            triangle(&mut mask, side, s * 0.00, s * 0.80, s * 0.50, s * 0.30, s * 0.50, s * 0.08);
            triangle(&mut mask, side, s * 0.50, s * 0.08, s * 0.50, s * 0.30, s * 1.00, s * 0.80);
        }
        MaskShape::Staircase => {
            for i in 0..4 {
                let step = 0.25;
                rect(&mut mask, side, s * (i as f64 * step), s * (i as f64 * step), s * ((i + 1) as f64 * step), s);
            }
        }
        MaskShape::Trapezoid => {
            polygon(&mut mask, side, &[(s * 0.20, s * 0.10), (s * 0.80, s * 0.10), (s * 0.95, s * 0.90), (s * 0.05, s * 0.90)]);
        }
        MaskShape::Parallelogram => {
            polygon(&mut mask, side, &[(s * 0.25, s * 0.10), (s * 0.95, s * 0.10), (s * 0.75, s * 0.90), (s * 0.05, s * 0.90)]);
        }
        MaskShape::Pentagon => {
            let (cx, cy, r) = (s / 2.0, s / 2.0, s / 2.0 - 0.5);
            let verts: Vec<(f64, f64)> = (0..5).map(|i| {
                let a = -PI / 2.0 + 2.0 * PI * i as f64 / 5.0;
                (cx + r * a.cos(), cy + r * a.sin())
            }).collect();
            polygon(&mut mask, side, &verts);
        }
        MaskShape::Octagon => {
            let (cx, cy, r) = (s / 2.0, s / 2.0, s / 2.0 - 0.3);
            let verts: Vec<(f64, f64)> = (0..8).map(|i| {
                let a = PI / 8.0 + 2.0 * PI * i as f64 / 8.0;
                (cx + r * a.cos(), cy + r * a.sin())
            }).collect();
            polygon(&mut mask, side, &verts);
        }
        MaskShape::Pinwheel => {
            let (cx, cy, hw, len) = (s / 2.0, s / 2.0, s * 0.12, s * 0.45);
            for k in 0..4 {
                let a = k as f64 * PI / 2.0 + PI / 8.0;
                let (ca, sa) = (a.cos(), a.sin());
                polygon(&mut mask, side, &[
                    (cx + len * ca - hw * sa, cy + len * sa + hw * ca),
                    (cx + len * ca + hw * sa, cy + len * sa - hw * ca),
                    (cx - len * ca + hw * sa, cy - len * sa - hw * ca),
                    (cx - len * ca - hw * sa, cy - len * sa + hw * ca),
                ]);
            }
            ellipse(&mut mask, side, cx, cy, s * 0.10, s * 0.10);
        }
        MaskShape::Gear => {
            let (cx, cy, inner, outer, tooth) = (s / 2.0, s / 2.0, s * 0.28, s * 0.42, s * 0.08);
            ellipse(&mut mask, side, cx, cy, inner, inner);
            for k in 0..8 {
                let a = 2.0 * PI * k as f64 / 8.0;
                let (ca, sa) = (a.cos(), a.sin());
                let (tx, ty) = (cx + outer * ca, cy + outer * sa);
                polygon(&mut mask, side, &[
                    (tx - tooth * sa - tooth * ca, ty + tooth * ca - tooth * sa),
                    (tx + tooth * sa - tooth * ca, ty - tooth * ca - tooth * sa),
                    (tx + tooth * sa + tooth * ca, ty - tooth * ca + tooth * sa),
                    (tx - tooth * sa + tooth * ca, ty + tooth * ca + tooth * sa),
                ]);
            }
        }
        MaskShape::LightningBolt => {
            polygon(&mut mask, side, &[
                (s * 0.55, s * 0.04), (s * 0.20, s * 0.55), (s * 0.50, s * 0.55),
                (s * 0.45, s * 0.96), (s * 0.80, s * 0.45), (s * 0.50, s * 0.45),
            ]);
        }
        MaskShape::Ribbon => {
            polygon(&mut mask, side, &[
                (s * 0.02, s * 0.50), (s * 0.20, s * 0.28), (s * 0.80, s * 0.28),
                (s * 0.98, s * 0.50), (s * 0.80, s * 0.72), (s * 0.20, s * 0.72),
            ]);
        }
        MaskShape::Flower => {
            let (cx, cy) = (s * 0.5, s * 0.5);
            ellipse(&mut mask, side, cx, cy, s * 0.18, s * 0.18);
            for i in 0..6 {
                let a = i as f64 * PI / 3.0;
                ellipse(&mut mask, side, cx + s * 0.30 * a.cos(), cy + s * 0.30 * a.sin(), s * 0.16, s * 0.10);
            }
        }
        MaskShape::SpinningTop => {
            triangle(&mut mask, side, s * 0.02, s * 0.08, s * 0.98, s * 0.08, s * 0.50, s * 0.52);
            triangle(&mut mask, side, s * 0.42, s * 0.52, s * 0.58, s * 0.52, s * 0.50, s * 0.94);
        }
        MaskShape::Lollipop => {
            ellipse(&mut mask, side, s * 0.50, s * 0.34, s * 0.30, s * 0.30);
            rect(&mut mask, side, s * 0.46, s * 0.64, s * 0.54, s * 0.94);
        }
        MaskShape::IceCream => {
            ellipse(&mut mask, side, s * 0.50, s * 0.34, s * 0.36, s * 0.32);
            triangle(&mut mask, side, s * 0.14, s * 0.60, s * 0.86, s * 0.60, s * 0.50, s * 0.94);
        }
        MaskShape::CrescentMoon => {
            ellipse(&mut mask, side, s * 0.48, s * 0.50, s * 0.40, s * 0.44);
            let mut cutout = vec![false; side * side];
            ellipse(&mut cutout, side, s * 0.60, s * 0.46, s * 0.32, s * 0.36);
            for i in 0..mask.len() {
                if cutout[i] { mask[i] = false; }
            }
        }
        MaskShape::GiftBox => {
            rect(&mut mask, side, s * 0.12, s * 0.38, s * 0.88, s * 0.90);
            rect(&mut mask, side, s * 0.44, s * 0.10, s * 0.56, s * 0.90);
            rect(&mut mask, side, s * 0.12, s * 0.44, s * 0.88, s * 0.56);
            ellipse(&mut mask, side, s * 0.38, s * 0.20, s * 0.10, s * 0.14);
            ellipse(&mut mask, side, s * 0.62, s * 0.20, s * 0.10, s * 0.14);
        }
        MaskShape::Anchor => {
            ellipse(&mut mask, side, s * 0.50, s * 0.22, s * 0.18, s * 0.16);
            let mut inner = vec![false; side * side];
            ellipse(&mut inner, side, s * 0.50, s * 0.22, s * 0.10, s * 0.09);
            for i in 0..mask.len() {
                if inner[i] { mask[i] = false; }
            }
            rect(&mut mask, side, s * 0.46, s * 0.22, s * 0.54, s * 0.88);
            rect(&mut mask, side, s * 0.10, s * 0.74, s * 0.90, s * 0.86);
            ellipse(&mut mask, side, s * 0.18, s * 0.80, s * 0.08, s * 0.08);
            ellipse(&mut mask, side, s * 0.82, s * 0.80, s * 0.08, s * 0.08);
        }
        MaskShape::Shield => {
            rect(&mut mask, side, s * 0.12, s * 0.08, s * 0.88, s * 0.72);
            triangle(&mut mask, side, s * 0.12, s * 0.72, s * 0.88, s * 0.72, s * 0.50, s * 0.96);
            ellipse(&mut mask, side, s * 0.22, s * 0.14, s * 0.10, s * 0.10);
            ellipse(&mut mask, side, s * 0.78, s * 0.14, s * 0.10, s * 0.10);
        }
        MaskShape::Rocket => {
            rect(&mut mask, side, s * 0.36, s * 0.28, s * 0.64, s * 0.82);
            triangle(&mut mask, side, s * 0.36, s * 0.28, s * 0.64, s * 0.28, s * 0.50, s * 0.06);
            triangle(&mut mask, side, s * 0.14, s * 0.68, s * 0.36, s * 0.68, s * 0.36, s * 0.90);
            triangle(&mut mask, side, s * 0.64, s * 0.68, s * 0.86, s * 0.68, s * 0.64, s * 0.90);
        }
        MaskShape::Sun => {
            let (cx, cy) = (s * 0.5, s * 0.5);
            ellipse(&mut mask, side, cx, cy, s * 0.22, s * 0.22);
            for i in 0..8 {
                let a = i as f64 * PI / 4.0;
                let (ca, sa) = (a.cos(), a.sin());
                let (tx, ty) = (cx + s * 0.38 * ca, cy + s * 0.38 * sa);
                let hw = s * 0.05;
                polygon(&mut mask, side, &[
                    (tx - hw * sa - s * 0.08 * ca, ty + hw * ca - s * 0.08 * sa),
                    (tx + hw * sa - s * 0.08 * ca, ty - hw * ca - s * 0.08 * sa),
                    (tx + hw * sa + s * 0.08 * ca, ty - hw * ca + s * 0.08 * sa),
                    (tx - hw * sa + s * 0.08 * ca, ty + hw * ca + s * 0.08 * sa),
                ]);
            }
        }
        MaskShape::Cloud => {
            ellipse(&mut mask, side, s * 0.30, s * 0.52, s * 0.22, s * 0.20);
            ellipse(&mut mask, side, s * 0.50, s * 0.42, s * 0.26, s * 0.24);
            ellipse(&mut mask, side, s * 0.70, s * 0.52, s * 0.22, s * 0.20);
            ellipse(&mut mask, side, s * 0.46, s * 0.62, s * 0.40, s * 0.16);
        }
        MaskShape::Umbrella => {
            let mut dome = vec![false; side * side];
            ellipse(&mut dome, side, s * 0.50, s * 0.40, s * 0.44, s * 0.36);
            for r in 0..side {
                if (r as f64 + 0.5) / s < 0.42 {
                    for c in 0..side {
                        if dome[r * side + c] { mask[r * side + c] = true; }
                    }
                }
            }
            rect(&mut mask, side, s * 0.47, s * 0.40, s * 0.53, s * 0.90);
            ellipse(&mut mask, side, s * 0.40, s * 0.90, s * 0.10, s * 0.06);
        }
        MaskShape::Key => {
            ellipse(&mut mask, side, s * 0.28, s * 0.50, s * 0.22, s * 0.22);
            let mut hole = vec![false; side * side];
            ellipse(&mut hole, side, s * 0.28, s * 0.50, s * 0.11, s * 0.11);
            for i in 0..mask.len() {
                if hole[i] { mask[i] = false; }
            }
            rect(&mut mask, side, s * 0.50, s * 0.46, s * 0.92, s * 0.54);
            rect(&mut mask, side, s * 0.72, s * 0.54, s * 0.80, s * 0.66);
            rect(&mut mask, side, s * 0.84, s * 0.54, s * 0.92, s * 0.62);
        }
        MaskShape::Bowtie => {
            triangle(&mut mask, side, s * 0.04, s * 0.12, s * 0.04, s * 0.88, s * 0.50, s * 0.50);
            triangle(&mut mask, side, s * 0.96, s * 0.12, s * 0.96, s * 0.88, s * 0.50, s * 0.50);
        }
        MaskShape::Gem => {
            polygon(&mut mask, side, &[
                (s * 0.20, s * 0.22), (s * 0.80, s * 0.22),
                (s * 0.96, s * 0.46), (s * 0.50, s * 0.94), (s * 0.04, s * 0.46),
            ]);
            rect(&mut mask, side, s * 0.20, s * 0.08, s * 0.80, s * 0.22);
        }
        MaskShape::Snowflake => {
            let (cx, cy, len, hw) = (s / 2.0, s / 2.0, s * 0.46, s * 0.045);
            for i in 0..6 {
                let a = i as f64 * PI / 3.0;
                let (ca, sa) = (a.cos(), a.sin());
                polygon(&mut mask, side, &[
                    (cx - hw * sa - len * ca, cy + hw * ca - len * sa),
                    (cx + hw * sa - len * ca, cy - hw * ca - len * sa),
                    (cx + hw * sa + len * ca, cy - hw * ca + len * sa),
                    (cx - hw * sa + len * ca, cy + hw * ca + len * sa),
                ]);
            }
            ellipse(&mut mask, side, cx, cy, s * 0.10, s * 0.10);
        }
        MaskShape::TeddyBear => {
            ellipse(&mut mask, side, s * 0.50, s * 0.62, s * 0.34, s * 0.32);
            ellipse(&mut mask, side, s * 0.50, s * 0.28, s * 0.22, s * 0.22);
            ellipse(&mut mask, side, s * 0.26, s * 0.18, s * 0.11, s * 0.10);
            ellipse(&mut mask, side, s * 0.74, s * 0.18, s * 0.11, s * 0.10);
            ellipse(&mut mask, side, s * 0.24, s * 0.72, s * 0.12, s * 0.10);
            ellipse(&mut mask, side, s * 0.76, s * 0.72, s * 0.12, s * 0.10);
            ellipse(&mut mask, side, s * 0.36, s * 0.90, s * 0.12, s * 0.08);
            ellipse(&mut mask, side, s * 0.64, s * 0.90, s * 0.12, s * 0.08);
        }
    }
    clean(mask, side)
}

fn star_fill(mask: &mut [bool], side: usize, points: usize) {
    let (cx, cy) = (side as f64 / 2.0, side as f64 / 2.0);
    let outer_r = side as f64 / 2.0 - 0.3;
    let inner_r = outer_r * 0.42;
    let step = PI / points as f64;
    for r in 0..side {
        for c in 0..side {
            let dx = c as f64 + 0.5 - cx;
            let dy = r as f64 + 0.5 - cy;
            let angle = dy.atan2(dx);
            let dist = (dx * dx + dy * dy).sqrt();
            let modv = ((angle + PI) / step) % 2.0;
            let limit = if modv < 1.0 {
                outer_r * modv + inner_r * (1.0 - modv)
            } else {
                outer_r * (2.0 - modv) + inner_r * (modv - 1.0)
            };
            if dist <= limit + 0.55 {
                set_cell(mask, side, r, c);
            }
        }
    }
}

fn pick_from_cycle(pool: &[MaskShape], cycle_one_based: u64, salt: u64) -> MaskShape {
    let idx0 = cycle_one_based.saturating_sub(1);
    let len = pool.len() as u64;
    let epoch = idx0 / len;
    let pos = (idx0 % len) as usize;
    let mut order: Vec<MaskShape> = pool.to_vec();
    let mut erng = Rng::seed_from_u64(epoch.wrapping_mul(999983).wrapping_add(salt));
    for i in (1..order.len()).rev() {
        let j = erng.gen_range(i + 1);
        order.swap(i, j);
    }
    order[pos]
}

pub fn pick_shape_for_level(
    level_number: u64,
    rng: &mut Rng,
    _boss_history: &mut Vec<MaskShape>,
    _god_history: &mut Vec<MaskShape>,
) -> MaskShape {
    match level_type_for(level_number) {
        LevelType::Tutorial => MaskShape::Square,
        LevelType::Normal => {
            if level_number >= 20 && rng.gen_f64() < 0.25 {
                MaskShape::Square
            } else {
                MaskShape::LongRectangle
            }
        }
        LevelType::Boss => pick_from_cycle(BOSS_SHAPES, boss_cycle_count(level_number), 0xB055_0017),
        LevelType::God => pick_from_cycle(GOD_SHAPES, god_cycle_count(level_number), 0x60D0_0043),
    }
}
