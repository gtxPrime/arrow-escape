use crate::masks::{pick_shape_for_level, shape_mask, square_mask};
use crate::model::{
    grid_size_for_level, level_type_for, ArrowDirection, ArrowSpec, Difficulty, LevelData,
    LevelType, MaskShape, OrphanDot, OrphanDotType, SnakeMechanic,
};
use crate::rng::Rng;
use crate::solver::{dfs_solve, greedy_solve, has_color_lock_deadlock};

const DR: [i32; 4] = [-1, 1, 0, 0];
const DC: [i32; 4] = [0, 0, -1, 1];

#[derive(Clone)]
struct GenArrow {
    path: Vec<usize>, // cell indices, [0] = head
    dr: i32,
    dc: i32,
    ray: Vec<usize>,
    blocked_by: Vec<usize>,
}

struct AddInfo {
    ray: Vec<usize>,
    out: Vec<usize>, // arrows blocking new arrow
    inn: Vec<usize>, // arrows blocked by new arrow
}

#[derive(Clone)]
struct Board {
    n: usize,
    in_mask: Vec<bool>,
    mask_cells: Vec<usize>,
    body: Vec<i32>,          // arrow id per cell, -1 = free
    ray_owners: Vec<Vec<usize>>, // arrows whose straight ray passes cell
    arrows: Vec<Option<GenArrow>>,
}

impl Board {
    fn new(n: usize, mask: &[bool]) -> Self {
        let total = n * n;
        let mut mask_cells = Vec::with_capacity(total);
        for (i, &m) in mask.iter().enumerate() {
            if m {
                mask_cells.push(i);
            }
        }
        Self {
            n,
            in_mask: mask.to_vec(),
            mask_cells,
            body: vec![-1; total],
            ray_owners: vec![Vec::new(); total],
            arrows: Vec::new(),
        }
    }

    #[inline]
    fn row_of(&self, cell: usize) -> i32 {
        (cell / self.n) as i32
    }

    #[inline]
    fn col_of(&self, cell: usize) -> i32 {
        (cell % self.n) as i32
    }

    #[inline]
    fn nb(&self, cell: usize, k: usize) -> Option<usize> {
        let r = (cell / self.n) as i32 + DR[k];
        let c = (cell % self.n) as i32 + DC[k];
        if r < 0 || r >= self.n as i32 || c < 0 || c >= self.n as i32 {
            None
        } else {
            Some(r as usize * self.n + c as usize)
        }
    }

    #[inline]
    fn free_nb_count(&self, cell: usize) -> usize {
        let mut cnt = 0;
        for k in 0..4 {
            if let Some(p) = self.nb(cell, k) {
                if self.in_mask[p] && self.body[p] < 0 {
                    cnt += 1;
                }
            }
        }
        cnt
    }

    fn free_cells(&self) -> Vec<usize> {
        self.mask_cells
            .iter()
            .copied()
            .filter(|&c| self.body[c] < 0)
            .collect()
    }

    fn build_ray(&self, head: usize, dr: i32, dc: i32) -> Vec<usize> {
        let mut out = Vec::with_capacity(self.n);
        let mut r = self.row_of(head) + dr;
        let mut c = self.col_of(head) + dc;
        let n_i = self.n as i32;
        while r >= 0 && r < n_i && c >= 0 && c < n_i {
            out.push(r as usize * self.n + c as usize);
            r += dr;
            c += dc;
        }
        out
    }

    fn reaches(&self, start: &[usize], targets: &[usize]) -> bool {
        if targets.is_empty() || start.is_empty() {
            return false;
        }
        let num = self.arrows.len();
        let mut is_target = vec![false; num];
        for &t in targets {
            if t < num {
                is_target[t] = true;
            }
        }
        let mut seen = vec![false; num];
        let mut stack: Vec<usize> = start.to_vec();
        while let Some(a) = stack.pop() {
            if a >= num || seen[a] {
                continue;
            }
            seen[a] = true;
            if is_target[a] {
                return true;
            }
            if let Some(ref node) = self.arrows[a] {
                for &b in &node.blocked_by {
                    if !seen[b] {
                        stack.push(b);
                    }
                }
            }
        }
        false
    }

    fn can_add(&self, path: &[usize], dr: i32, dc: i32) -> Option<AddInfo> {
        let ray = self.build_ray(path[0], dr, dc);
        let mut out = Vec::new();
        for &c in &ray {
            if path.contains(&c) {
                return None; // Keep visuals clean: no self-ray intersection
            }
            let o = self.body[c];
            if o >= 0 {
                let ou = o as usize;
                if !out.contains(&ou) {
                    out.push(ou);
                }
            }
        }
        let mut inn = Vec::new();
        for &c in path {
            for &s in &self.ray_owners[c] {
                if !inn.contains(&s) {
                    inn.push(s);
                }
            }
        }
        if !out.is_empty() && !inn.is_empty() {
            for &o in &out {
                if inn.contains(&o) {
                    return None; // 2-cycle
                }
            }
            if self.reaches(&out, &inn) {
                return None;
            }
        }
        Some(AddInfo { ray, out, inn })
    }

    fn add(&mut self, path: Vec<usize>, dr: i32, dc: i32, info: AddInfo) -> usize {
        let id = self.arrows.len();
        for &c in &path {
            self.body[c] = id as i32;
        }
        for &c in &info.ray {
            self.ray_owners[c].push(id);
        }
        for &j in &info.inn {
            if let Some(ref mut a) = self.arrows[j] {
                if !a.blocked_by.contains(&id) {
                    a.blocked_by.push(id);
                }
            }
        }
        self.arrows.push(Some(GenArrow {
            path,
            dr,
            dc,
            ray: info.ray,
            blocked_by: info.out,
        }));
        id
    }

    fn remove(&mut self, id: usize) {
        if let Some(a) = self.arrows[id].take() {
            for c in a.path {
                self.body[c] = -1;
            }
            for c in a.ray {
                self.ray_owners[c].retain(|&x| x != id);
            }
            for maybe_o in &mut self.arrows {
                if let Some(ref mut o) = maybe_o {
                    o.blocked_by.retain(|&x| x != id);
                }
            }
        }
    }

    fn can_extend(&self, id: usize, cell: usize) -> bool {
        let Some(ref a) = self.arrows[id] else {
            return false;
        };
        if a.ray.contains(&cell) {
            return false;
        }
        let tail = *a.path.last().unwrap();
        // Anti-square: cell may not touch other body cells of same arrow except tail
        for k in 0..4 {
            if let Some(p) = self.nb(cell, k) {
                if p != tail && a.path.contains(&p) {
                    return false;
                }
            }
        }
        let inn: Vec<usize> = self.ray_owners[cell]
            .iter()
            .copied()
            .filter(|&j| j != id)
            .collect();
        if inn.is_empty() {
            return true;
        }
        !self.reaches(&a.blocked_by, &inn)
    }

    fn extend(&mut self, id: usize, cell: usize) {
        if let Some(ref mut a) = self.arrows[id] {
            a.path.push(cell);
        }
        self.body[cell] = id as i32;
        let owners = self.ray_owners[cell].clone();
        for j in owners {
            if j != id {
                if let Some(ref mut aj) = self.arrows[j] {
                    if !aj.blocked_by.contains(&id) {
                        aj.blocked_by.push(id);
                    }
                }
            }
        }
    }
}

struct CandidateBoard {
    arrows: Vec<ArrowSpec>,
    holes: Vec<(u8, u8)>,
    chain_depth: usize,
    initially_free: usize,
    decoys: usize,
    avg_blockers: f64,
    avg_len: f64,
    len2_frac: f64,
}

struct FullGenParams {
    min_len: usize,
    avg_len: f64,
    max_len: usize,
    turn_bias: f64,
    block_bias: f64,
    candidates: usize,
}

fn params_for_level(level: u64, ltype: LevelType, grid_size: u8) -> FullGenParams {
    let gs = grid_size as f64;
    let p = ((level.min(1000) as f64 - 4.0) / 350.0).clamp(0.0, 1.0);

    // Longer, more engaging snakes as levels progress!
    let mut avg_len = 5.5 + 7.0 * p + (gs - 15.0).max(0.0) * 0.14;
    if ltype == LevelType::Boss {
        avg_len += 1.2;
    } else if ltype == LevelType::God {
        avg_len += 2.0;
    }
    avg_len = avg_len.clamp(5.0, 16.5);

    let max_len = ((12.0 + gs * 0.65) as usize).clamp(12, 36);
    let min_len = if level <= 10 { 3 } else { 4 };
    let mut turn_bias = 0.68 + 0.20 * p;
    if ltype.is_special() {
        turn_bias = (turn_bias + 0.06).min(0.90);
    }
    let block_bias = 0.45 + 0.50 * p;

    let mut candidates = 5 + ((level / 30).min(20) as usize);
    if ltype.is_special() {
        candidates += 3;
    }
    candidates = candidates.clamp(5, 16);
    if grid_size >= 34 {
        candidates = candidates.min(10);
    }

    FullGenParams {
        min_len,
        avg_len,
        max_len,
        turn_bias,
        block_bias,
        candidates,
    }
}

pub struct LevelGenerator {
    boss_history: Vec<MaskShape>,
    god_history: Vec<MaskShape>,
}

impl LevelGenerator {
    pub fn new() -> Self {
        Self {
            boss_history: Vec::new(),
            god_history: Vec::new(),
        }
    }

    pub fn generate_level(
        &mut self,
        level_number: u64,
        grid_size_override: Option<u8>,
        seed_override: Option<u64>,
        quick: bool,
    ) -> LevelData {
        if level_number <= 3 && grid_size_override.is_none() {
            return match level_number {
                1 => tutorial_1(),
                2 => tutorial_2(),
                _ => tutorial_3(),
            };
        }

        let ltype = level_type_for(level_number);
        let mut grid_size = grid_size_override.unwrap_or_else(|| grid_size_for_level(level_number));
        if grid_size_override.is_none() {
            if level_number == 213 {
                grid_size = 32;
            } else if level_number == 395 {
                grid_size = 35;
            } else if level_number == 437 {
                grid_size = 36;
            }
        }

        let seed = seed_override.unwrap_or_else(|| level_number.wrapping_mul(7919).wrapping_add(314159));
        let mut rng = Rng::seed_from_u64(seed);
        let mask_shape = pick_shape_for_level(level_number, &mut rng, &mut self.boss_history, &mut self.god_history);
        let mask = shape_mask(mask_shape, grid_size as usize, &mut rng);

        if let Some(level) = self.generate_full_board(
            level_number,
            grid_size,
            &mask,
            ltype,
            mask_shape,
            seed,
            quick,
        ) {
            return level;
        }

        // Guaranteed fallback on square mask if a tricky silhouette fails
        let sq_mask = square_mask(grid_size as usize);
        if let Some(level) = self.generate_full_board(
            level_number,
            grid_size,
            &sq_mask,
            ltype,
            MaskShape::Square,
            seed.wrapping_add(999983),
            true,
        ) {
            return level;
        }

        tutorial_1_sized(level_number, grid_size, &mask, mask_shape)
    }

    pub fn generate_daily_challenge(&mut self, seed: u64) -> LevelData {
        self.generate_level(480, Some(21), Some(seed), true)
    }

    #[allow(clippy::too_many_arguments)]
    fn generate_full_board(
        &self,
        level_number: u64,
        grid_size: u8,
        mask: &[bool],
        ltype: LevelType,
        mask_shape: MaskShape,
        base_seed: u64,
        quick: bool,
    ) -> Option<LevelData> {
        let fp = params_for_level(level_number, ltype, grid_size);
        let cand_count = if quick { 2 } else { fp.candidates };
        let retry_limit = if quick { 2 } else { 3 };

        let mut results = Vec::with_capacity(cand_count);
        for v in 0..cand_count {
            let mut best_r = None;
            for retry in 0..retry_limit {
                let s = base_seed
                    .wrapping_add((v as u64 + 1).wrapping_mul(104729))
                    .wrapping_add((retry as u64).wrapping_mul(1299709));
                let mut rng = Rng::seed_from_u64(s);
                if let Some(r) = generate_candidate_board(grid_size as usize, mask, &fp, &mut rng) {
                    if r.arrows.len() <= 255 {
                        best_r = Some(r);
                        break;
                    }
                }
            }
            if let Some(r) = best_r {
                results.push(r);
            }
        }

        if results.is_empty() {
            return None;
        }

        rank_candidates(&mut results);

        for (i, cand) in results.iter().enumerate() {
            for allow_dots in [true, false] {
                if let Some(lvl) = finish_level(
                    cand,
                    level_number,
                    grid_size,
                    mask,
                    ltype,
                    mask_shape,
                    base_seed.wrapping_add(31 * (i as u64 + 1)),
                    allow_dots,
                ) {
                    return Some(lvl);
                }
            }
        }
        None
    }
}

fn generate_candidate_board(
    n: usize,
    mask: &[bool],
    fp: &FullGenParams,
    rng: &mut Rng,
) -> Option<CandidateBoard> {
    let mut b = Board::new(n, mask);
    let mask_len = b.mask_cells.len();
    if mask_len < 4 {
        return None;
    }

    // Pass 1: Long coiled snakes (prefer len >= min_len)
    fill_board(&mut b, rng, fp.min_len, fp.avg_len, fp.max_len, fp.turn_bias, fp.block_bias, None);

    // Pass 2: Repair pockets & holes
    let repair_rounds = if n >= 30 { 650 } else { 500 };
    for _ in 0..repair_rounds {
        let free = b.free_cells();
        if free.is_empty() {
            break;
        }
        let orphan = free[rng.gen_range(free.len())];
        let mut near = Vec::new();
        for k in 0..4 {
            if let Some(p) = b.nb(orphan, k) {
                let id = b.body[p];
                if id >= 0 && !near.contains(&(id as usize)) {
                    near.push(id as usize);
                }
            }
        }
        rng.shuffle(&mut near);
        let take = if near.is_empty() {
            0
        } else {
            1 + rng.gen_range(near.len().min(3))
        };

        let mut region = vec![orphan];
        for i in 0..take {
            let id = near[i];
            if let Some(ref a) = b.arrows[id] {
                for &c in &a.path {
                    if !region.contains(&c) {
                        region.push(c);
                    }
                }
            }
            b.remove(id);
        }
        let snap = region.clone();
        for c in snap {
            for k in 0..4 {
                if let Some(p) = b.nb(c, k) {
                    if b.in_mask[p] && b.body[p] < 0 && !region.contains(&p) {
                        region.push(p);
                    }
                }
            }
        }
        fill_board(&mut b, rng, 3, fp.avg_len, fp.max_len, 0.25, fp.block_bias, Some(&region));
    }

    // Pass 3: Stub elimination — merge 2-cell stubs into longer winding snakes!
    eliminate_stubs(&mut b, rng, fp);

    // Final tail absorption
    absorb_tails(&mut b);

    let holes = b.free_cells();
    let coverage = 1.0 - (holes.len() as f64 / mask_len as f64);
    if coverage < 0.90 {
        return None;
    }

    evaluate_candidate(&b, &holes)
}

#[allow(clippy::too_many_arguments)]
fn fill_board(
    b: &mut Board,
    rng: &mut Rng,
    min_len_pref: usize,
    avg_len: f64,
    max_len: usize,
    turn_bias: f64,
    block_bias: f64,
    region: Option<&[usize]>,
) {
    let mut stuck = vec![false; b.n * b.n];
    let mut guard = 0usize;

    while guard < 15000 {
        guard += 1;
        let mut seed: Option<usize> = None;
        let mut best_fn = 99usize;
        let mut ties = 0usize;

        for &c in &b.mask_cells {
            if b.body[c] >= 0 || stuck[c] {
                continue;
            }
            if let Some(reg) = region {
                if !reg.contains(&c) {
                    continue;
                }
            }
            let fn_cnt = b.free_nb_count(c);
            if fn_cnt < best_fn {
                best_fn = fn_cnt;
                seed = Some(c);
                ties = 1;
            } else if fn_cnt == best_fn {
                ties += 1;
                if rng.gen_range(ties) == 0 {
                    seed = Some(c);
                }
            }
        }

        let Some(seed_cell) = seed else { break };
        if best_fn == 0 {
            stuck[seed_cell] = true;
            continue;
        }

        let target_len = sample_len(rng, avg_len, max_len, min_len_pref);
        let mut placed = false;

        // First try growing a long coiled path (>= min_len_pref)
        for attempt in 0..4 {
            let want = if attempt == 0 {
                target_len
            } else {
                (target_len * 3 / 4).max(min_len_pref)
            };
            let path = grow_snake(b, seed_cell, want, turn_bias, rng);
            if path.len() >= min_len_pref && try_place(b, &path, min_len_pref, block_bias, rng) {
                placed = true;
                break;
            }
        }

        // Only allow short fallback (2..3) if no longer placement worked
        if !placed {
            for t in 0..4 {
                let want = if t < 2 { 4 } else { 2 + rng.gen_range(2) };
                let path = grow_snake(b, seed_cell, want, turn_bias, rng);
                if path.len() >= 2 && try_place(b, &path, 2, block_bias, rng) {
                    placed = true;
                    break;
                }
            }
        }

        if !placed {
            stuck[seed_cell] = true;
        }
    }

    absorb_tails(b);
}

fn sample_len(rng: &mut Rng, avg: f64, max_len: usize, min_len: usize) -> usize {
    // Bimodal-long: 25% extra-long boss snakes, 75% normal distribution around avg
    let r = rng.gen_f64();
    if r < 0.25 {
        let lo = (max_len * 65 / 100).max(min_len + 2);
        return (lo + rng.gen_range((max_len.saturating_sub(lo)) + 1)).clamp(min_len, max_len);
    }
    let u = (1.0 - rng.gen_f64()).max(1e-9);
    let v = rng.gen_f64();
    let g = (-2.0 * u.ln()).sqrt() * (2.0 * std::f64::consts::PI * v).cos();
    (avg + g * (avg * 0.35)).round().clamp(min_len as f64, max_len as f64) as usize
}

/// Warnsdorff + high-tangle + coil-hugging snake growth.
fn grow_snake(b: &Board, seed: usize, target_len: usize, turn_bias: f64, rng: &mut Rng) -> Vec<usize> {
    let mut path = Vec::with_capacity(target_len);
    path.push(seed);
    let mut in_path = vec![false; b.n * b.n];
    in_path[seed] = true;

    let mut last_dir: Option<(i32, i32)> = None;
    let mut straight_run = 0usize;

    while path.len() < target_len {
        let cur = *path.last().unwrap();
        let cur_r = b.row_of(cur);
        let cur_c = b.col_of(cur);

        // (score, tie, cell, dr, dc) — lower score is better
        let mut cands: Vec<(i32, usize, usize, i32, i32)> = Vec::with_capacity(4);
        for k in 0..4 {
            let Some(nbc) = b.nb(cur, k) else { continue };
            if !b.in_mask[nbc] || b.body[nbc] >= 0 || in_path[nbc] {
                continue;
            }
            // Anti-square: may not touch any cell in current path except `cur`
            let mut touches_self = false;
            for k2 in 0..4 {
                if let Some(p) = b.nb(nbc, k2) {
                    if p != cur && in_path[p] {
                        touches_self = true;
                        break;
                    }
                }
            }
            if touches_self {
                continue;
            }

            let mut fn_cnt = 0i32;
            let mut hug_bonus = 0i32;
            for k2 in 0..4 {
                if let Some(p) = b.nb(nbc, k2) {
                    if b.in_mask[p] && b.body[p] < 0 && !in_path[p] {
                        fn_cnt += 1;
                    } else if !b.in_mask[p] || b.body[p] >= 0 {
                        hug_bonus += 1;
                    }
                } else {
                    hug_bonus += 1;
                }
            }

            let dr = b.row_of(nbc) - cur_r;
            let dc = b.col_of(nbc) - cur_c;
            let is_straight = last_dir == Some((dr, dc));

            let mut score = fn_cnt * 10 - hug_bonus * 2;
            if is_straight {
                if straight_run >= 3 {
                    score += 25; // Strongly force turns to create winding coils
                } else if rng.gen_f64() < turn_bias {
                    score += 12;
                }
            }
            cands.push((score, rng.gen_range(1 << 20), nbc, dr, dc));
        }

        if cands.is_empty() {
            break;
        }
        cands.sort_unstable_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
        let pick = if rng.gen_f64() < 0.82 {
            &cands[0]
        } else {
            &cands[rng.gen_range(cands.len())]
        };

        if last_dir == Some((pick.3, pick.4)) {
            straight_run += 1;
        } else {
            straight_run = 1;
        }
        last_dir = Some((pick.3, pick.4));
        path.push(pick.2);
        in_path[pick.2] = true;
    }
    path
}

fn try_place(b: &mut Board, path: &[usize], min_len: usize, block_bias: f64, rng: &mut Rng) -> bool {
    let mut len = path.len();
    while len >= min_len {
        let slice = &path[..len];
        let mut opts: Vec<(Vec<usize>, i32, i32, AddInfo, i32)> = Vec::with_capacity(2);

        for e in 0..2 {
            let ends: Vec<usize> = if e == 0 {
                slice.to_vec()
            } else {
                slice.iter().copied().rev().collect()
            };
            let dr = b.row_of(ends[0]) - b.row_of(ends[1]);
            let dc = b.col_of(ends[0]) - b.col_of(ends[1]);
            if let Some(info) = b.can_add(&ends, dr, dc) {
                // Score favors heads whose exit ray crosses other arrows (harder!)
                // and that are themselves blocked by multiple arrows rather than free on move 1.
                let score = (info.out.len() as i32) * 3 + (info.inn.len() as i32)
                    + if info.out.len() >= 2 { 2 } else { 0 };
                opts.push((ends, dr, dc, info, score));
            }
        }

        if !opts.is_empty() {
            let chosen = if opts.len() > 1 && rng.gen_f64() < block_bias {
                if opts[0].4 >= opts[1].4 {
                    opts.swap_remove(0)
                } else {
                    opts.swap_remove(1)
                }
            } else {
                let idx = rng.gen_range(opts.len());
                opts.swap_remove(idx)
            };
            b.add(chosen.0, chosen.1, chosen.2, chosen.3);
            return true;
        }
        len -= 1;
    }
    false
}

fn absorb_tails(b: &mut Board) {
    let mut changed = true;
    while changed {
        changed = false;
        for idx in 0..b.mask_cells.len() {
            let c = b.mask_cells[idx];
            if b.body[c] >= 0 {
                continue;
            }
            for k in 0..4 {
                let Some(nbc) = b.nb(c, k) else { continue };
                let id = b.body[nbc];
                if id < 0 {
                    continue;
                }
                let idu = id as usize;
                let is_tail = b.arrows[idu]
                    .as_ref()
                    .is_some_and(|a| *a.path.last().unwrap() == nbc);
                if is_tail && b.can_extend(idu, c) {
                    b.extend(idu, c);
                    changed = true;
                    break;
                }
            }
        }
    }
}

/// Replaces 2-cell stubs by merging them with adjacent short arrows into longer snakes.
fn eliminate_stubs(b: &mut Board, rng: &mut Rng, fp: &FullGenParams) {
    let mut stub_ids: Vec<usize> = b
        .arrows
        .iter()
        .enumerate()
        .filter_map(|(id, a)| a.as_ref().filter(|x| x.path.len() == 2).map(|_| id))
        .collect();
    rng.shuffle(&mut stub_ids);

    for stub_id in stub_ids {
        let Some(stub) = b.arrows[stub_id].clone() else { continue };
        if stub.path.len() != 2 {
            continue;
        }

        // First try extending an adjacent arrow's tail into one or both stub cells
        // Find adjacent short arrows (len <= 5) to merge into a larger pocket
        let mut neighbors = Vec::new();
        for &c in &stub.path {
            for k in 0..4 {
                if let Some(p) = b.nb(c, k) {
                    let nid = b.body[p];
                    if nid >= 0 && nid as usize != stub_id && !neighbors.contains(&(nid as usize)) {
                        if let Some(ref na) = b.arrows[nid as usize] {
                            if na.path.len() <= 5 {
                                neighbors.push(nid as usize);
                            }
                        }
                    }
                }
            }
        }
        if neighbors.is_empty() {
            continue;
        }
        rng.shuffle(&mut neighbors);

        // Snapshot affected arrows so we can roll back if the re-weave doesn't improve length
        let mut removed = vec![(stub_id, stub)];
        let mut pocket = Vec::new();
        for &c in &removed[0].1.path {
            pocket.push(c);
        }
        for &nid in neighbors.iter().take(2) {
            if let Some(na) = b.arrows[nid].clone() {
                for &c in &na.path {
                    if !pocket.contains(&c) {
                        pocket.push(c);
                    }
                }
                removed.push((nid, na));
            }
        }

        let snapshot = b.clone();
        let before_active = b.arrows.iter().filter(|a| a.is_some()).count();
        let before_len = b.arrows.len();

        for &(rid, _) in &removed {
            b.remove(rid);
        }

        let seed_cell = pocket[rng.gen_range(pocket.len())];
        let long_path = grow_snake(b, seed_cell, pocket.len().min(fp.max_len), 0.45, rng);
        let merged_ok = long_path.len() >= 4 && try_place(b, &long_path, 4, fp.block_bias, rng);

        if merged_ok {
            fill_board(b, rng, 3, fp.avg_len, fp.max_len, 0.25, fp.block_bias, Some(&pocket));
            let remaining_free = pocket.iter().filter(|&&c| b.body[c] < 0).count();
            let after_active = b.arrows.iter().filter(|a| a.is_some()).count();
            let added_stubs = b.arrows[before_len..]
                .iter()
                .flatten()
                .filter(|a| a.path.len() == 2)
                .count();
            if remaining_free == 0 && after_active < before_active && added_stubs == 0 {
                continue;
            }
        }

        *b = snapshot;
    }
}

fn evaluate_candidate(b: &Board, holes: &[usize]) -> Option<CandidateBoard> {
    let mut active_ids = Vec::new();
    let mut id_map = vec![usize::MAX; b.arrows.len()];
    for (id, a) in b.arrows.iter().enumerate() {
        if a.is_some() {
            id_map[id] = active_ids.len();
            active_ids.push(id);
        }
    }
    let count = active_ids.len();
    if count == 0 {
        return None;
    }

    let mut remaining = vec![0usize; count];
    let mut dependents = vec![Vec::new(); count];
    let mut blocker_sum = 0usize;

    for (new_i, &old_id) in active_ids.iter().enumerate() {
        let a = b.arrows[old_id].as_ref().unwrap();
        let mut deg = 0usize;
        for &dep_old in &a.blocked_by {
            let dep_new = id_map[dep_old];
            if dep_new != usize::MAX {
                dependents[dep_new].push(new_i);
                deg += 1;
            }
        }
        remaining[new_i] = deg;
        blocker_sum += deg;
    }

    let mut depth = vec![0usize; count];
    let mut queue = Vec::with_capacity(count);
    let mut initially_free = 0usize;
    for i in 0..count {
        if remaining[i] == 0 {
            depth[i] = 1;
            queue.push(i);
            initially_free += 1;
        }
    }

    let mut head = 0usize;
    let mut chain_depth = 0usize;
    while head < queue.len() {
        let u = queue[head];
        head += 1;
        chain_depth = chain_depth.max(depth[u]);
        for &v in &dependents[u] {
            depth[v] = depth[v].max(depth[u] + 1);
            remaining[v] -= 1;
            if remaining[v] == 0 {
                queue.push(v);
            }
        }
    }
    if queue.len() != count {
        return None; // Cycle detected
    }

    let mut decoys = 0usize;
    let mut total_len = 0usize;
    let mut len2_count = 0usize;
    let mut specs = Vec::with_capacity(count);

    for (new_i, &old_id) in active_ids.iter().enumerate() {
        let a = b.arrows[old_id].as_ref().unwrap();
        let deg = a.blocked_by.iter().filter(|&&x| id_map[x] != usize::MAX).count();
        if deg == 1 && depth[new_i] >= 4 {
            decoys += 1;
        }
        total_len += a.path.len();
        if a.path.len() == 2 {
            len2_count += 1;
        }
        let path = a
            .path
            .iter()
            .map(|&c| (b.row_of(c) as u8, b.col_of(c) as u8))
            .collect();
        specs.push(ArrowSpec {
            direction: ArrowDirection::from_delta(a.dr, a.dc),
            mechanic: SnakeMechanic::Standard,
            is_part_of_pattern: true,
            color_group: None,
            path,
        });
    }

    Some(CandidateBoard {
        arrows: specs,
        holes: holes
            .iter()
            .map(|&c| (b.row_of(c) as u8, b.col_of(c) as u8))
            .collect(),
        chain_depth,
        initially_free,
        decoys,
        avg_blockers: blocker_sum as f64 / count as f64,
        avg_len: total_len as f64 / count as f64,
        len2_frac: len2_count as f64 / count as f64,
    })
}

fn z_scores(vals: &[f64]) -> Vec<f64> {
    let mean = vals.iter().sum::<f64>() / vals.len() as f64;
    let var = vals.iter().map(|&x| (x - mean) * (x - mean)).sum::<f64>() / vals.len() as f64;
    let sd = var.sqrt();
    if sd < 1e-9 {
        vec![0.0; vals.len()]
    } else {
        vals.iter().map(|&x| (x - mean) / sd).collect()
    }
}

fn rank_candidates(rs: &mut [CandidateBoard]) {
    if rs.len() < 2 {
        return;
    }
    let z_chain = z_scores(&rs.iter().map(|r| r.chain_depth as f64).collect::<Vec<_>>());
    let z_free = z_scores(&rs.iter().map(|r| r.initially_free as f64).collect::<Vec<_>>());
    let z_decoy = z_scores(&rs.iter().map(|r| r.decoys as f64).collect::<Vec<_>>());
    let z_blk = z_scores(&rs.iter().map(|r| r.avg_blockers).collect::<Vec<_>>());
    let z_len = z_scores(&rs.iter().map(|r| r.avg_len).collect::<Vec<_>>());
    let z_l2 = z_scores(&rs.iter().map(|r| r.len2_frac).collect::<Vec<_>>());
    let z_hole = z_scores(&rs.iter().map(|r| r.holes.len() as f64).collect::<Vec<_>>());

    let mut indexed: Vec<(usize, f64)> = (0..rs.len())
        .map(|i| {
            let sc = 1.15 * z_chain[i]
                - 0.95 * z_free[i]
                + 0.70 * z_decoy[i]
                + 0.55 * z_blk[i]
                + 0.75 * z_len[i]
                - 0.85 * z_l2[i]
                - 0.45 * z_hole[i];
            (i, sc)
        })
        .collect();
    indexed.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
    let mut ordered: Vec<Option<CandidateBoard>> = rs
        .iter()
        .map(|c| Some(CandidateBoard {
            arrows: c.arrows.clone(),
            holes: c.holes.clone(),
            chain_depth: c.chain_depth,
            initially_free: c.initially_free,
            decoys: c.decoys,
            avg_blockers: c.avg_blockers,
            avg_len: c.avg_len,
            len2_frac: c.len2_frac,
        }))
        .collect();
    for (dst, (src, _)) in indexed.into_iter().enumerate() {
        rs[dst] = ordered[src].take().unwrap();
    }
}

#[allow(clippy::too_many_arguments)]
fn finish_level(
    cand: &CandidateBoard,
    level_number: u64,
    grid_size: u8,
    mask: &[bool],
    ltype: LevelType,
    mask_shape: MaskShape,
    pair_seed: u64,
    allow_dots: bool,
) -> Option<LevelData> {
    let mut arrows = cand.arrows.clone();
    if level_number >= 16 {
        let mut prng = Rng::seed_from_u64(pair_seed);
        hard_pair_mix(&mut arrows, level_number, ltype, grid_size as usize, &mut prng);
    }

    let dots = if allow_dots && level_number >= 21 {
        let mut drng = Rng::seed_from_u64(pair_seed ^ 0x5bd1e995);
        carve_deflectors(
            &mut arrows,
            grid_size as usize,
            mask.iter().filter(|&&m| m).count(),
            level_number,
            ltype,
            &cand.holes,
            &mut drng,
        )
    } else {
        Vec::new()
    };

    let mut orphan_dots = Vec::new();
    let mut has_dot = vec![false; grid_size as usize * grid_size as usize];
    for d in dots {
        has_dot[d.row as usize * grid_size as usize + d.col as usize] = true;
        orphan_dots.push(d);
    }
    for &(hr, hc) in &cand.holes {
        if !has_dot[hr as usize * grid_size as usize + hc as usize] {
            orphan_dots.push(OrphanDot {
                row: hr,
                col: hc,
                dot_type: OrphanDotType::Neutral,
            });
        }
    }

    let mut level = LevelData {
        level_number,
        grid_size,
        mask_shape,
        difficulty: difficulty_for(level_number, ltype),
        pattern_name: name_for(ltype, level_number),
        arrows,
        solution_order: Vec::new(),
        mask: mask.to_vec(),
        orphan_dots,
    };

    let (greedy_order, _) = greedy_solve(&level)?;
    if grid_size <= 20 {
        let strict = dfs_solve(&level, 6000)?;
        level.solution_order = strict;
    } else {
        level.solution_order = greedy_order;
    }
    Some(level)
}

fn pair_count_for(level: u64, ltype: LevelType, arrow_count: usize) -> usize {
    let ac = arrow_count as f64;
    let mut pairs = match ltype {
        LevelType::God => {
            if level < 30 { 3 }
            else if level < 60 { (ac * 0.22).floor().clamp(3.0, 7.0) as usize }
            else if level < 150 { (ac * 0.30).floor().clamp(4.0, 10.0) as usize }
            else { (ac * 0.35).floor().clamp(5.0, 14.0) as usize }
        }
        LevelType::Boss => {
            if level < 30 { 2 }
            else if level < 60 { (ac * 0.18).floor().clamp(2.0, 5.0) as usize }
            else if level < 150 { (ac * 0.25).floor().clamp(3.0, 8.0) as usize }
            else { (ac * 0.30).floor().clamp(4.0, 12.0) as usize }
        }
        _ => {
            if level < 25 { 1 }
            else if level < 45 { (ac * 0.14).floor().clamp(1.0, 3.0) as usize }
            else if level < 80 { (ac * 0.20).floor().clamp(2.0, 5.0) as usize }
            else if level < 150 { (ac * 0.25).floor().clamp(3.0, 8.0) as usize }
            else if level < 300 { (ac * 0.28).floor().clamp(4.0, 10.0) as usize }
            else { (ac * 0.32).floor().clamp(5.0, 14.0) as usize }
        }
    };
    if level >= 150 {
        pairs += 1;
    }
    pairs.clamp(1, 36).min(arrow_count / 3)
}

fn layer_depth(blocked_by: &[Vec<usize>], rep: &[usize]) -> Option<Vec<usize>> {
    let n = blocked_by.len();
    let mut is_node = vec![false; n];
    for i in 0..n {
        is_node[rep[i]] = true;
    }
    let mut deps: Vec<Vec<usize>> = vec![Vec::new(); n];
    for x in 0..n {
        for &y in &blocked_by[x] {
            let (u, v) = (rep[x], rep[y]);
            if u != v && !deps[u].contains(&v) {
                deps[u].push(v);
            }
        }
    }
    let mut users: Vec<Vec<usize>> = vec![Vec::new(); n];
    let mut rem = vec![0usize; n];
    let mut nodes = 0usize;
    for u in 0..n {
        if !is_node[u] {
            continue;
        }
        nodes += 1;
        rem[u] = deps[u].len();
        for &v in &deps[u] {
            users[v].push(u);
        }
    }
    let mut depth = vec![0usize; n];
    let mut queue = Vec::with_capacity(nodes);
    for u in 0..n {
        if is_node[u] && rem[u] == 0 {
            depth[u] = 1;
            queue.push(u);
        }
    }
    let mut head = 0usize;
    while head < queue.len() {
        let u = queue[head];
        head += 1;
        for &w in &users[u] {
            depth[w] = depth[w].max(depth[u] + 1);
            rem[w] -= 1;
            if rem[w] == 0 {
                queue.push(w);
            }
        }
    }
    if queue.len() == nodes {
        Some(depth)
    } else {
        None
    }
}

fn hard_pair_mix(
    arrows: &mut [ArrowSpec],
    level: u64,
    ltype: LevelType,
    n: usize,
    rng: &mut Rng,
) {
    let count = arrows.len();
    if count < 4 || level < 16 {
        return;
    }
    let want = pair_count_for(level, ltype, count);
    let mut owner = vec![-1i32; n * n];
    for (i, a) in arrows.iter().enumerate() {
        for &(r, c) in &a.path {
            owner[r as usize * n + c as usize] = i as i32;
        }
    }

    let mut blocked_by = vec![Vec::new(); count];
    for (i, a) in arrows.iter().enumerate() {
        let (dr, dc) = a.direction.delta();
        let mut r = a.path[0].0 as i32 + dr;
        let mut c = a.path[0].1 as i32 + dc;
        while r >= 0 && r < n as i32 && c >= 0 && c < n as i32 {
            let o = owner[r as usize * n + c as usize];
            if o >= 0 && o as usize != i && !blocked_by[i].contains(&(o as usize)) {
                blocked_by[i].push(o as usize);
            }
            r += dr;
            c += dc;
        }
    }

    let mut rep: Vec<usize> = (0..count).collect();
    let Some(base) = layer_depth(&blocked_by, &rep) else { return };

    let blocked_ids: Vec<usize> = (0..count).filter(|&i| !blocked_by[i].is_empty()).collect();
    if blocked_ids.len() < 2 {
        return;
    }

    let min_dist = (n as i32 / 4).clamp(2, 15);
    let hardness = ((level.min(1000) as f64 - 16.0) / 300.0).clamp(0.0, 1.0);
    let mut used = vec![false; count];
    let mut made = 0u8;

    for _ in 0..want {
        let mut cands: Vec<(f64, usize, usize)> = Vec::new();
        for _ in 0..140 {
            let x = blocked_ids[rng.gen_range(blocked_ids.len())];
            let y = blocked_ids[rng.gen_range(blocked_ids.len())];
            if x == y || used[x] || used[y] {
                continue;
            }
            let dist = (arrows[x].path[0].0 as i32 - arrows[y].path[0].0 as i32).abs()
                + (arrows[x].path[0].1 as i32 - arrows[y].path[0].1 as i32).abs();
            if dist < min_dist {
                continue;
            }
            if blocked_by[x].contains(&y) || blocked_by[y].contains(&x) {
                continue;
            }
            let mut inter = 0usize;
            for u in &blocked_by[x] {
                if blocked_by[y].contains(u) {
                    inter += 1;
                }
            }
            let union_len = blocked_by[x].len() + blocked_by[y].len() - inter;
            let sym_diff = union_len - inter;
            let links = blocked_by[x].iter().chain(blocked_by[y].iter()).filter(|&&u| used[u]).count();
            let score = (base[x] + base[y]) as f64
                + 0.5 * union_len as f64
                + 0.5 * sym_diff as f64
                + 4.0 * links as f64;
            cands.push((score, x, y));
        }
        if cands.is_empty() {
            continue;
        }
        cands.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal));
        let start = ((1.0 - hardness) * (cands.len() - 1) as f64 * 0.5).round() as usize;
        for k in 0..cands.len() {
            let (_, x, y) = cands[(start + k) % cands.len()];
            let mut rep2 = rep.clone();
            rep2[y] = x;
            if layer_depth(&blocked_by, &rep2).is_none() {
                continue;
            }
            rep = rep2;
            used[x] = true;
            used[y] = true;
            arrows[x].mechanic = SnakeMechanic::ColorLock;
            arrows[x].color_group = Some(made);
            arrows[y].mechanic = SnakeMechanic::ColorLock;
            arrows[y].color_group = Some(made);
            made += 1;
            break;
        }
    }

    // Safety check against color-lock deadlock
    let dummy_level = LevelData {
        level_number: level,
        grid_size: n as u8,
        mask_shape: MaskShape::Square,
        difficulty: Difficulty::Medium,
        pattern_name: String::new(),
        arrows: arrows.to_vec(),
        solution_order: Vec::new(),
        mask: vec![true; n * n],
        orphan_dots: Vec::new(),
    };
    if has_color_lock_deadlock(&dummy_level) {
        for a in arrows.iter_mut() {
            a.mechanic = SnakeMechanic::Standard;
            a.color_group = None;
        }
    }
}

fn carve_deflectors(
    arrows: &mut [ArrowSpec],
    n: usize,
    mask_size: usize,
    level: u64,
    ltype: LevelType,
    holes: &[(u8, u8)],
    rng: &mut Rng,
) -> Vec<OrphanDot> {
    if level <= 20 {
        return Vec::new();
    }
    let p = ((level.min(1000) as f64 - 21.0) / 380.0).clamp(0.0, 1.0);
    let mut frac = 0.012 + 0.03 * p;
    if ltype.is_special() {
        frac *= 1.3;
    }
    frac = frac.min(0.045);
    let want = (mask_size as f64 * frac).round() as usize;
    if want == 0 {
        return Vec::new();
    }

    let mut ray_count = vec![0usize; n * n];
    for a in arrows.iter() {
        let (dr, dc) = a.direction.delta();
        let mut r = a.path[0].0 as i32 + dr;
        let mut c = a.path[0].1 as i32 + dc;
        while r >= 0 && r < n as i32 && c >= 0 && c < n as i32 {
            ray_count[r as usize * n + c as usize] += 1;
            r += dr;
            c += dc;
        }
    }

    let mut cands: Vec<(f64, usize, Option<usize>)> = Vec::new();
    for &(hr, hc) in holes {
        let idx = hr as usize * n + hc as usize;
        if ray_count[idx] > 0 {
            cands.push((ray_count[idx] as f64 + 2.0 + rng.gen_f64(), idx, None));
        }
    }
    for (i, a) in arrows.iter().enumerate() {
        if a.path.len() < 4 {
            continue;
        }
        let (tr, tc) = *a.path.last().unwrap();
        let idx = tr as usize * n + tc as usize;
        if ray_count[idx] > 0 {
            cands.push((ray_count[idx] as f64 + rng.gen_f64(), idx, Some(i)));
        }
    }
    cands.sort_by(|a, b| b.0.partial_cmp(&a.0).unwrap_or(std::cmp::Ordering::Equal));

    let min_dist = (n as i32 / 5).clamp(2, 6);
    let mut dots: Vec<OrphanDot> = Vec::new();

    let eval_rounds = |arrs: &[ArrowSpec], dts: &[OrphanDot]| -> Option<usize> {
        let test_lvl = LevelData {
            level_number: level,
            grid_size: n as u8,
            mask_shape: MaskShape::Square,
            difficulty: Difficulty::Medium,
            pattern_name: String::new(),
            arrows: arrs.to_vec(),
            solution_order: Vec::new(),
            mask: vec![true; n * n],
            orphan_dots: dts.to_vec(),
        };
        if has_color_lock_deadlock(&test_lvl) {
            return None;
        }
        greedy_solve(&test_lvl).map(|(_, rounds)| rounds)
    };

    let Some(mut cur_rounds) = eval_rounds(arrows, &dots) else { return dots };
    let mut budget = want * 3;

    for (_, cell, maybe_ai) in cands {
        if dots.len() >= want || budget == 0 {
            break;
        }
        budget -= 1;
        let cr = (cell / n) as i32;
        let cc = (cell % n) as i32;
        if dots.iter().any(|d| (d.row as i32 - cr).abs() + (d.col as i32 - cc).abs() < min_dist) {
            continue;
        }

        let mut removed_tail = None;
        if let Some(ai) = maybe_ai {
            if arrows[ai].path.len() < 4 {
                continue;
            }
            removed_tail = arrows[ai].path.pop();
        }

        let mut best_rounds = 0usize;
        let mut best_type = None;
        for dir in [ArrowDirection::Up, ArrowDirection::Down, ArrowDirection::Left, ArrowDirection::Right] {
            dots.push(OrphanDot {
                row: cr as u8,
                col: cc as u8,
                dot_type: dir.to_dot_type(),
            });
            if let Some(r) = eval_rounds(arrows, &dots) {
                if r >= cur_rounds && r > best_rounds {
                    best_rounds = r;
                    best_type = Some(dir.to_dot_type());
                }
            }
            dots.pop();
        }

        if let Some(bt) = best_type {
            dots.push(OrphanDot {
                row: cr as u8,
                col: cc as u8,
                dot_type: bt,
            });
            cur_rounds = best_rounds;
        } else if let (Some(ai), Some(t)) = (maybe_ai, removed_tail) {
            arrows[ai].path.push(t);
        }
    }

    dots
}

fn difficulty_for(level: u64, ltype: LevelType) -> Difficulty {
    if level <= 3 {
        Difficulty::Tutorial
    } else if ltype == LevelType::God {
        if level >= 200 { Difficulty::Legend } else { Difficulty::Master }
    } else if ltype == LevelType::Boss {
        if level >= 150 { Difficulty::Master } else { Difficulty::Expert }
    } else if level < 25 {
        Difficulty::Easy
    } else if level < 80 {
        Difficulty::Medium
    } else if level < 200 {
        Difficulty::Hard
    } else {
        Difficulty::Expert
    }
}

fn name_for(ltype: LevelType, level: u64) -> String {
    match ltype {
        LevelType::Tutorial => format!("Tutorial {level}"),
        LevelType::Boss => format!("Boss #{level}"),
        LevelType::God => format!("God #{level}"),
        LevelType::Normal => format!("Stage {level}"),
    }
}

fn tutorial_1() -> LevelData {
    LevelData {
        level_number: 1,
        grid_size: 10,
        mask_shape: MaskShape::Square,
        difficulty: Difficulty::Tutorial,
        pattern_name: "Tutorial 1".into(),
        arrows: vec![
            ArrowSpec {
                direction: ArrowDirection::Right,
                mechanic: SnakeMechanic::Standard,
                is_part_of_pattern: true,
                color_group: None,
                path: vec![(4, 5), (4, 4)],
            },
            ArrowSpec {
                direction: ArrowDirection::Up,
                mechanic: SnakeMechanic::Standard,
                is_part_of_pattern: true,
                color_group: None,
                path: vec![(5, 5), (6, 5)],
            },
            ArrowSpec {
                direction: ArrowDirection::Up,
                mechanic: SnakeMechanic::Standard,
                is_part_of_pattern: true,
                color_group: None,
                path: vec![(7, 5), (8, 5)],
            },
        ],
        solution_order: vec![0, 1, 2],
        mask: square_mask(10),
        orphan_dots: Vec::new(),
    }
}

fn tutorial_2() -> LevelData {
    LevelData {
        level_number: 2,
        grid_size: 10,
        mask_shape: MaskShape::Square,
        difficulty: Difficulty::Tutorial,
        pattern_name: "Tutorial 2".into(),
        arrows: vec![
            ArrowSpec {
                direction: ArrowDirection::Up,
                mechanic: SnakeMechanic::ColorLock,
                is_part_of_pattern: true,
                color_group: Some(0),
                path: vec![(5, 4), (6, 4)],
            },
            ArrowSpec {
                direction: ArrowDirection::Right,
                mechanic: SnakeMechanic::ColorLock,
                is_part_of_pattern: true,
                color_group: Some(0),
                path: vec![(5, 6), (5, 5)],
            },
            ArrowSpec {
                direction: ArrowDirection::Left,
                mechanic: SnakeMechanic::Standard,
                is_part_of_pattern: true,
                color_group: None,
                path: vec![(4, 4), (4, 5)],
            },
        ],
        solution_order: vec![2, 0, 1],
        mask: square_mask(10),
        orphan_dots: Vec::new(),
    }
}

fn tutorial_3() -> LevelData {
    LevelData {
        level_number: 3,
        grid_size: 10,
        mask_shape: MaskShape::Square,
        difficulty: Difficulty::Tutorial,
        pattern_name: "Tutorial 3".into(),
        arrows: vec![
            ArrowSpec {
                direction: ArrowDirection::Up,
                mechanic: SnakeMechanic::Standard,
                is_part_of_pattern: true,
                color_group: None,
                path: vec![(6, 4), (7, 4)],
            },
            ArrowSpec {
                direction: ArrowDirection::Down,
                mechanic: SnakeMechanic::Standard,
                is_part_of_pattern: true,
                color_group: None,
                path: vec![(4, 6), (3, 6)],
            },
        ],
        solution_order: vec![1, 0],
        mask: square_mask(10),
        orphan_dots: vec![OrphanDot {
            row: 5,
            col: 4,
            dot_type: OrphanDotType::Right,
        }],
    }
}

fn tutorial_1_sized(level_number: u64, grid_size: u8, mask: &[bool], mask_shape: MaskShape) -> LevelData {
    let mid = grid_size / 2;
    LevelData {
        level_number,
        grid_size,
        mask_shape,
        difficulty: Difficulty::Easy,
        pattern_name: format!("Stage {level_number}"),
        arrows: vec![ArrowSpec {
            direction: ArrowDirection::Right,
            mechanic: SnakeMechanic::Standard,
            is_part_of_pattern: true,
            color_group: None,
            path: vec![(mid, mid), (mid, mid.saturating_sub(1))],
        }],
        solution_order: vec![0],
        mask: mask.to_vec(),
        orphan_dots: Vec::new(),
    }
}
