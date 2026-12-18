use crate::model::{LevelData, OrphanDotType, SnakeMechanic};

/// Runtime-exact greedy solver. Returns `Some((clear_order, rounds))` if solvable.
/// Works up to 40x40 grids in microseconds with zero heap churn in inner loops.
pub fn greedy_solve(level: &LevelData) -> Option<(Vec<u16>, usize)> {
    let n = level.grid_size as usize;
    let num_arrows = level.arrows.len();
    if num_arrows == 0 {
        return Some((Vec::new(), 0));
    }

    let mut board = vec![0u16; n * n]; // 0 = empty, arrow_idx + 1 = occupied
    for (i, a) in level.arrows.iter().enumerate() {
        let mark = (i + 1) as u16;
        for &(r, c) in &a.path {
            board[r as usize * n + c as usize] = mark;
        }
    }

    let mut active_dots = vec![false; n * n];
    let mut dot_types = vec![OrphanDotType::Neutral; n * n];
    for d in &level.orphan_dots {
        let idx = d.row as usize * n + d.col as usize;
        active_dots[idx] = true;
        dot_types[idx] = d.dot_type;
    }

    let mut partner = vec![-1i32; num_arrows];
    let mut group_first = [ -1i32; 256 ];
    for (i, a) in level.arrows.iter().enumerate() {
        if a.mechanic == SnakeMechanic::ColorLock {
            if let Some(g) = a.color_group {
                let gi = g as usize;
                if group_first[gi] < 0 {
                    group_first[gi] = i as i32;
                } else {
                    let p = group_first[gi] as usize;
                    partner[i] = p as i32;
                    partner[p] = i as i32;
                }
            }
        }
    }

    let mut alive = vec![true; num_arrows];
    let mut remaining = num_arrows;
    let mut order = Vec::with_capacity(num_arrows);
    let mut rounds = 0usize;
    let mut visited = vec![0u32; n * n];
    let mut token = 1u32;
    let mut consumed_buf = Vec::with_capacity(16);

    while remaining > 0 {
        let mut wave = Vec::new();
        for i in 0..num_arrows {
            if !alive[i] {
                continue;
            }
            let p = partner[i];
            if p >= 0 {
                let pu = p as usize;
                if i > pu || !alive[pu] {
                    continue;
                }
                token = token.wrapping_add(1);
                if token == 0 {
                    visited.fill(0);
                    token = 1;
                }
                if !simulate_exit(level, n, i, Some(pu), &board, &active_dots, &dot_types, &mut visited, token, None) {
                    continue;
                }
                token = token.wrapping_add(1);
                if token == 0 {
                    visited.fill(0);
                    token = 1;
                }
                if !simulate_exit(level, n, pu, Some(i), &board, &active_dots, &dot_types, &mut visited, token, None) {
                    continue;
                }
                wave.push(i);
            } else {
                token = token.wrapping_add(1);
                if token == 0 {
                    visited.fill(0);
                    token = 1;
                }
                if simulate_exit(level, n, i, None, &board, &active_dots, &dot_types, &mut visited, token, None) {
                    wave.push(i);
                }
            }
        }

        if wave.is_empty() {
            return None;
        }
        rounds += 1;

        for i in wave {
            if !alive[i] {
                continue;
            }
            let p = partner[i];
            if p >= 0 {
                let pu = p as usize;
                if !alive[pu] {
                    continue;
                }
                token = token.wrapping_add(1);
                if token == 0 {
                    visited.fill(0);
                    token = 1;
                }
                consumed_buf.clear();
                if !simulate_exit(level, n, i, Some(pu), &board, &active_dots, &dot_types, &mut visited, token, Some(&mut consumed_buf)) {
                    continue;
                }
                let mut consumed_p = Vec::new();
                token = token.wrapping_add(1);
                if token == 0 {
                    visited.fill(0);
                    token = 1;
                }
                if !simulate_exit(level, n, pu, Some(i), &board, &active_dots, &dot_types, &mut visited, token, Some(&mut consumed_p)) {
                    continue;
                }

                alive[i] = false;
                alive[pu] = false;
                remaining -= 2;
                for &(r, c) in &level.arrows[i].path {
                    board[r as usize * n + c as usize] = 0;
                }
                for &(r, c) in &level.arrows[pu].path {
                    board[r as usize * n + c as usize] = 0;
                }
                for &idx in consumed_buf.iter().chain(consumed_p.iter()) {
                    active_dots[idx] = false;
                }
                order.push(i as u16);
                order.push(pu as u16);
            } else {
                token = token.wrapping_add(1);
                if token == 0 {
                    visited.fill(0);
                    token = 1;
                }
                consumed_buf.clear();
                if !simulate_exit(level, n, i, None, &board, &active_dots, &dot_types, &mut visited, token, Some(&mut consumed_buf)) {
                    continue;
                }
                alive[i] = false;
                remaining -= 1;
                for &(r, c) in &level.arrows[i].path {
                    board[r as usize * n + c as usize] = 0;
                }
                for &idx in &consumed_buf {
                    active_dots[idx] = false;
                }
                order.push(i as u16);
            }
        }
    }

    Some((order, rounds))
}

#[allow(clippy::too_many_arguments)]
fn simulate_exit(
    level: &LevelData,
    n: usize,
    arrow_idx: usize,
    ignore_idx: Option<usize>,
    board: &[u16],
    active_dots: &[bool],
    dot_types: &[OrphanDotType],
    visited: &mut [u32],
    token: u32,
    mut consumed_out: Option<&mut Vec<usize>>,
) -> bool {
    let arrow = &level.arrows[arrow_idx];
    let mut dir = arrow.direction;
    let (hr, hc) = arrow.path[0];
    let (mut dr, mut dc) = dir.delta();
    let mut r = hr as i32 + dr;
    let mut c = hc as i32 + dc;

    let self_mark = (arrow_idx + 1) as u16;
    let ignore_mark = ignore_idx.map(|x| (x + 1) as u16).unwrap_or(0);

    while r >= 0 && r < n as i32 && c >= 0 && c < n as i32 {
        let idx = r as usize * n + c as usize;
        if visited[idx] == token {
            return false;
        }
        visited[idx] = token;

        if active_dots[idx] {
            if let Some(ref mut out) = consumed_out {
                out.push(idx);
            }
            if let Some(new_dir) = dot_types[idx].to_direction() {
                dir = new_dir;
            }
        } else {
            let val = board[idx];
            if val != 0 && val != self_mark && val != ignore_mark {
                return false;
            }
        }

        let d = dir.delta();
        dr = d.0;
        dc = d.1;
        r += dr;
        c += dc;
    }

    true
}

/// Exact bounded DFS solver for small/medium grids (<= 22).
pub fn dfs_solve(level: &LevelData, max_states: usize) -> Option<Vec<u16>> {
    // Fast path: if greedy already finds a solution, return it immediately!
    if let Some((order, _)) = greedy_solve(level) {
        return Some(order);
    }

    let n = level.grid_size as usize;
    let num_arrows = level.arrows.len();
    let mut board = vec![0u16; n * n];
    for (i, a) in level.arrows.iter().enumerate() {
        let mark = (i + 1) as u16;
        for &(r, c) in &a.path {
            board[r as usize * n + c as usize] = mark;
        }
    }

    let mut active_dots = vec![false; n * n];
    let mut dot_types = vec![OrphanDotType::Neutral; n * n];
    for d in &level.orphan_dots {
        let idx = d.row as usize * n + d.col as usize;
        active_dots[idx] = true;
        dot_types[idx] = d.dot_type;
    }

    let mut partner = vec![-1i32; num_arrows];
    let mut group_first = [-1i32; 256];
    for (i, a) in level.arrows.iter().enumerate() {
        if a.mechanic == SnakeMechanic::ColorLock {
            if let Some(g) = a.color_group {
                let gi = g as usize;
                if group_first[gi] < 0 {
                    group_first[gi] = i as i32;
                } else {
                    let p = group_first[gi] as usize;
                    partner[i] = p as i32;
                    partner[p] = i as i32;
                }
            }
        }
    }

    let mut alive = vec![true; num_arrows];
    let mut visited_exit = vec![0u32; n * n];
    let mut token = 1u32;
    let mut order = Vec::with_capacity(num_arrows);
    let mut states = 0usize;
    let mut seen_states = std::collections::HashSet::<u64>::new();

    let mut arrow_hash = 0u64;
    for i in 0..num_arrows {
        arrow_hash ^= splitmix64(i as u64 + 1);
    }
    let mut dot_hash = 0u64;
    for (idx, &act) in active_dots.iter().enumerate() {
        if act {
            dot_hash ^= splitmix64(idx as u64 + 100_000);
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn dfs(
        level: &LevelData,
        n: usize,
        num_arrows: usize,
        remaining: usize,
        board: &mut [u16],
        active_dots: &mut [bool],
        dot_types: &[OrphanDotType],
        partner: &[i32],
        alive: &mut [bool],
        visited_exit: &mut [u32],
        token: &mut u32,
        order: &mut Vec<u16>,
        states: &mut usize,
        max_states: usize,
        seen_states: &mut std::collections::HashSet<u64>,
        arrow_hash: u64,
        dot_hash: u64,
    ) -> bool {
        if remaining == 0 {
            return true;
        }
        if *states >= max_states {
            return false;
        }
        let state_key = arrow_hash ^ dot_hash.rotate_left(19);
        if !seen_states.insert(state_key) {
            return false;
        }
        *states += 1;

        for i in (0..num_arrows).rev() {
            if !alive[i] {
                continue;
            }
            let p = partner[i];
            if p >= 0 {
                let pu = p as usize;
                if i > pu || !alive[pu] {
                    continue;
                }
                let mut c1 = Vec::new();
                *token = token.wrapping_add(1);
                if *token == 0 { visited_exit.fill(0); *token = 1; }
                if !simulate_exit(level, n, i, Some(pu), board, active_dots, dot_types, visited_exit, *token, Some(&mut c1)) {
                    continue;
                }
                let mut c2 = Vec::new();
                *token = token.wrapping_add(1);
                if *token == 0 { visited_exit.fill(0); *token = 1; }
                if !simulate_exit(level, n, pu, Some(i), board, active_dots, dot_types, visited_exit, *token, Some(&mut c2)) {
                    continue;
                }

                alive[i] = false;
                alive[pu] = false;
                for &(r, c) in &level.arrows[i].path { board[r as usize * n + c as usize] = 0; }
                for &(r, c) in &level.arrows[pu].path { board[r as usize * n + c as usize] = 0; }
                let mut turned_off = Vec::new();
                let mut dh = dot_hash;
                for idx in c1.into_iter().chain(c2.into_iter()) {
                    if active_dots[idx] {
                        active_dots[idx] = false;
                        turned_off.push(idx);
                        dh ^= splitmix64(idx as u64 + 100_000);
                    }
                }
                let ah = arrow_hash ^ splitmix64(i as u64 + 1) ^ splitmix64(pu as u64 + 1);
                order.push(i as u16);
                order.push(pu as u16);
                if dfs(level, n, num_arrows, remaining - 2, board, active_dots, dot_types, partner, alive, visited_exit, token, order, states, max_states, seen_states, ah, dh) {
                    return true;
                }
                order.pop();
                order.pop();
                for idx in turned_off { active_dots[idx] = true; }
                for &(r, c) in &level.arrows[pu].path { board[r as usize * n + c as usize] = (pu + 1) as u16; }
                for &(r, c) in &level.arrows[i].path { board[r as usize * n + c as usize] = (i + 1) as u16; }
                alive[pu] = true;
                alive[i] = true;
            } else {
                let mut c1 = Vec::new();
                *token = token.wrapping_add(1);
                if *token == 0 { visited_exit.fill(0); *token = 1; }
                if !simulate_exit(level, n, i, None, board, active_dots, dot_types, visited_exit, *token, Some(&mut c1)) {
                    continue;
                }
                alive[i] = false;
                for &(r, c) in &level.arrows[i].path { board[r as usize * n + c as usize] = 0; }
                let mut turned_off = Vec::new();
                let mut dh = dot_hash;
                for idx in c1 {
                    if active_dots[idx] {
                        active_dots[idx] = false;
                        turned_off.push(idx);
                        dh ^= splitmix64(idx as u64 + 100_000);
                    }
                }
                let ah = arrow_hash ^ splitmix64(i as u64 + 1);
                order.push(i as u16);
                if dfs(level, n, num_arrows, remaining - 1, board, active_dots, dot_types, partner, alive, visited_exit, token, order, states, max_states, seen_states, ah, dh) {
                    return true;
                }
                order.pop();
                for idx in turned_off { active_dots[idx] = true; }
                for &(r, c) in &level.arrows[i].path { board[r as usize * n + c as usize] = (i + 1) as u16; }
                alive[i] = true;
            }
        }
        false
    }

    if dfs(
        level,
        n,
        num_arrows,
        num_arrows,
        &mut board,
        &mut active_dots,
        &dot_types,
        &partner,
        &mut alive,
        &mut visited_exit,
        &mut token,
        &mut order,
        &mut states,
        max_states,
        &mut seen_states,
        arrow_hash,
        dot_hash,
    ) {
        Some(order)
    } else {
        None
    }
}

#[inline]
fn splitmix64(mut x: u64) -> u64 {
    x = x.wrapping_add(0x9E3779B97F4A7C15);
    x = (x ^ (x >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
    x = (x ^ (x >> 27)).wrapping_mul(0x94D049BB133111EB);
    x ^ (x >> 31)
}

#[inline]
pub fn has_color_lock_deadlock(level: &LevelData) -> bool {
    let n = level.grid_size as usize;
    let mut owner = vec![-1i32; n * n];
    for (i, a) in level.arrows.iter().enumerate() {
        for &(r, c) in &a.path {
            owner[r as usize * n + c as usize] = i as i32;
        }
    }
    let mut dots = vec![None; n * n];
    for d in &level.orphan_dots {
        dots[d.row as usize * n + d.col as usize] = Some(d.dot_type);
    }

    let mut groups: std::collections::HashMap<u8, Vec<usize>> = std::collections::HashMap::new();
    for (i, a) in level.arrows.iter().enumerate() {
        if a.mechanic == SnakeMechanic::ColorLock {
            if let Some(g) = a.color_group {
                groups.entry(g).or_default().push(i);
            }
        }
    }
    for pair in groups.values() {
        if pair.len() != 2 {
            continue;
        }
        let (a_idx, b_idx) = (pair[0], pair[1]);
        if ray_hits_arrow(&level.arrows[a_idx], b_idx as i32, n, &owner, &dots)
            || ray_hits_arrow(&level.arrows[b_idx], a_idx as i32, n, &owner, &dots)
        {
            return true;
        }
    }
    false
}

fn ray_hits_arrow(
    arrow: &crate::model::ArrowSpec,
    target_id: i32,
    n: usize,
    owner: &[i32],
    dots: &[Option<OrphanDotType>],
) -> bool {
    let mut dir = arrow.direction;
    let (hr, hc) = arrow.path[0];
    let (mut dr, mut dc) = dir.delta();
    let mut r = hr as i32 + dr;
    let mut c = hc as i32 + dc;
    let mut seen = vec![false; n * n];
    while r >= 0 && r < n as i32 && c >= 0 && c < n as i32 {
        let idx = r as usize * n + c as usize;
        if seen[idx] {
            return false;
        }
        seen[idx] = true;
        if let Some(dt) = dots[idx] {
            if let Some(nd) = dt.to_direction() {
                dir = nd;
            }
        } else if owner[idx] == target_id {
            return true;
        }
        let d = dir.delta();
        dr = d.0;
        dc = d.1;
        r += dr;
        c += dc;
    }
    false
}
