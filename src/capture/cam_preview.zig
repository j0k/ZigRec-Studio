//! Черновик кадра: как будет выглядеть запись — экран и круг с камерой.
//!
//! Обычное окно программы, а не слой поверх всего стола: прежнее слоёное
//! окно лезло в скриншоты и в «Ножницы» (Win+Shift+S), и казалось, будто
//! система повисла. Здесь — снимок выбранного куска экрана, поверх него
//! круг с живой камерой, ровно в том размере и месте, что уйдут в файл.
//!
//! Экран снимается **редко** (три раза в секунду): черновик показывает, что
//! и где будет, а не кино. При перетаскивании новый снимок не берётся вовсе —
//! двигается готовый, поэтому мышь не «плывёт» и не дёргается.
//!
//! Себя из снимка вырезаем: окно черновика закрашивается в снимке тёмным
//! прямоугольником. Иначе получалась бесконечная галерея — превью в превью
//! в превью, — и она же мешала тащить кружок.
const std = @import("std");
const builtin = @import("builtin");
const win32 = @import("../win32.zig");
const c = win32.c;
const camera = @import("camera.zig");
const bubble = @import("bubble.zig");
const types = @import("capture_types.zig");

pub const Rect = types.Rect;

const class_name = "ZigRecCamPreview";
const timer_id: usize = 17;
/// Три снимка в секунду: экран в черновике и так меняется медленно.
const tick_ms: u32 = 2000;
/// Больше этого окно не раскрываем — оно не должно закрывать работу.
const max_frame_w: i32 = 720;
/// Ширина кольца, за которое берутся, чтобы менять размер, в точках окна.
const rim: i32 = 8;

pub const View = struct {
    /// Заголовок окна: слова выбирает тот, кто показывает (язык интерфейса).
    title: []const u8 = "ZigRec - превью",
    /// Что снимаем: прямоугольник рабочего стола.
    area: Rect,
    device_id: []const u8,
    cam_w: u32 = 0,
    cam_h: u32 = 0,
    size_pct: u8 = bubble.default_size_pct,
    margin_pct: u8 = bubble.default_margin_pct,
    corner: bubble.Corner = .bottom_right,
    mirror: bool = true,
    border: u8 = 3,
    /// Место кружка: тысячные доли ширины и высоты области. Минус — угол.
    fx: i32 = -1,
    fy: i32 = -1,
};

pub fn cameraBusy() bool {
    return camera.busy();
}

pub const wm_moved = c.WM_APP + 61;
pub const wm_closed = c.WM_APP + 62;
pub const wm_resized = c.WM_APP + 63;
pub var moved_fx: i32 = 0;
pub var moved_fy: i32 = 0;
pub var resized_pct: u8 = 0;

const Mode = enum { none, move, resize };

const State = struct {
    hwnd: c.HWND = null,
    owner: c.HWND = null,
    view: View = .{ .area = .{ .width = 0, .height = 0 }, .device_id = "" },
    area: Rect = .{ .width = 0, .height = 0 },

    frame_w: i32 = 0,
    frame_h: i32 = 0,
    mem_dc: c.HDC = null,
    bmp: c.HBITMAP = null,
    bits: ?[*]u8 = null,
    /// Чистый снимок экрана: круг рисуется в отдельную копию, поэтому
    /// перерисовка не тащит за собой старый круг.
    bg: ?[]u8 = null,
    scale: f32 = 1,

    cam: ?*camera.Capture = null,
    cam_w: u32 = 0,
    cam_h: u32 = 0,
    style: bubble.Style = .{},

    mode: Mode = .none,
    /// Пока тянут за край, центр круга стоит на месте: иначе рост
    /// сдвигает центр под курсор, и размер дёргается.
    resize_cx: i32 = 0,
    resize_cy: i32 = 0,
    resizing: bool = false,
    drag_dx: i32 = 0,
    drag_dy: i32 = 0,
    sig: u64 = 0,
    allocator: std.mem.Allocator = std.heap.page_allocator,
};

var state: State = .{};

const halftone = 4;

fn wide(comptime s: []const u8) [:0]const u16 {
    return std.unicode.utf8ToUtf16LeStringLiteral(s);
}

/// Заголовок переводится на лету: язык меняется без перезапуска окна.
fn setTitle(hwnd: c.HWND, text: []const u8) void {
    var buf: [128]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&buf, text) catch return;
    buf[n] = 0;
    _ = c.SetWindowTextW(hwnd, @ptrCast(&buf));
}

/// Область в пикселях окна: масштаб один на всё — и снимок, и круг.
fn place() bubble.Placement {
    const d = bubble.diameterFor(state.area.width, state.area.height, state.view.size_pct);
    if (state.resizing) {
        const dd: i32 = @intCast(d);
        const fw: i32 = @intCast(state.area.width);
        const fh: i32 = @intCast(state.area.height);
        return .{
            .x = std.math.clamp(state.resize_cx - @divTrunc(dd, 2), 0, @max(fw - dd, 0)),
            .y = std.math.clamp(state.resize_cy - @divTrunc(dd, 2), 0, @max(fh - dd, 0)),
            .diameter = d,
        };
    }
    const fw: i32 = @intCast(state.area.width);
    const fh: i32 = @intCast(state.area.height);
    const dd: i32 = @intCast(d);
    if (state.view.fx >= 0 and state.view.fy >= 0) {
        const max_x = @max(fw - dd, 0);
        const max_y = @max(fh - dd, 0);
        return .{
            .x = std.math.clamp(@divTrunc(state.view.fx * fw, 1000), 0, max_x),
            .y = std.math.clamp(@divTrunc(state.view.fy * fh, 1000), 0, max_y),
            .diameter = d,
        };
    }
    return bubble.layout(state.area.width, state.area.height, state.view.size_pct, state.view.margin_pct, state.view.corner);
}

fn dropSurface() void {
    if (state.bmp != null) {
        _ = c.DeleteObject(@ptrCast(state.bmp));
        state.bmp = null;
    }
    if (state.mem_dc != null) {
        _ = c.DeleteDC(state.mem_dc);
        state.mem_dc = null;
    }
    if (state.bg) |b| state.allocator.free(b);
    state.bg = null;
    state.bits = null;
    state.frame_w = 0;
    state.frame_h = 0;
}

fn makeSurface(w: i32, h: i32) bool {
    if (w < 16 or h < 16 or w > 4096 or h > 4096) return false;
    if (state.frame_w == w and state.frame_h == h and state.bmp != null and state.bg != null) return true;
    dropSurface();

    state.mem_dc = c.CreateCompatibleDC(null);
    if (state.mem_dc == null) return false;
    var info = std.mem.zeroes(c.BITMAPINFO);
    info.bmiHeader.biSize = @sizeOf(c.BITMAPINFOHEADER);
    info.bmiHeader.biWidth = w;
    info.bmiHeader.biHeight = -h;
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = c.BI_RGB;

    var bits: ?*anyopaque = null;
    const bmp = c.CreateDIBSection(state.mem_dc, &info, c.DIB_RGB_COLORS, &bits, null, 0);
    if (bmp == null or bits == null) {
        _ = c.DeleteDC(state.mem_dc);
        state.mem_dc = null;
        return false;
    }
    _ = c.SelectObject(state.mem_dc, @ptrCast(bmp));
    state.bmp = bmp;
    state.bits = @ptrCast(bits);
    state.frame_w = w;
    state.frame_h = h;

    state.bg = state.allocator.alloc(u8, @as(usize, @intCast(w)) * @as(usize, @intCast(h)) * 4) catch null;
    if (state.bg == null) return false;
    @memset(state.bg.?, 0);
    return true;
}

fn frameSize() usize {
    return @as(usize, @intCast(state.frame_w)) * @as(usize, @intCast(state.frame_h)) * 4;
}

/// Закрасить в снимке место, где стоит само окно: иначе превью показывает
/// превью в превью — и тащить кружок становится невозможно.
fn maskSelf(buf: []u8) void {
    var wr: c.RECT = undefined;
    if (c.GetWindowRect(state.hwnd, &wr) == 0) return;
    const ax: f32 = @floatFromInt(state.area.x);
    const ay: f32 = @floatFromInt(state.area.y);
    var x0: i32 = @intFromFloat((@as(f32, @floatFromInt(wr.left)) - ax) * state.scale);
    var y0: i32 = @intFromFloat((@as(f32, @floatFromInt(wr.top)) - ay) * state.scale);
    var x1: i32 = @intFromFloat((@as(f32, @floatFromInt(wr.right)) - ax) * state.scale);
    var y1: i32 = @intFromFloat((@as(f32, @floatFromInt(wr.bottom)) - ay) * state.scale);
    x0 = std.math.clamp(x0, 0, state.frame_w);
    y0 = std.math.clamp(y0, 0, state.frame_h);
    x1 = std.math.clamp(x1, 0, state.frame_w);
    y1 = std.math.clamp(y1, 0, state.frame_h);
    if (x1 <= x0 or y1 <= y0) return;

    var y = y0;
    while (y < y1) : (y += 1) {
        var x = x0;
        const row = @as(usize, @intCast(y)) * @as(usize, @intCast(state.frame_w)) * 4;
        while (x < x1) : (x += 1) {
            const off = row + @as(usize, @intCast(x)) * 4;
            buf[off + 0] = 34;
            buf[off + 1] = 34;
            buf[off + 2] = 38;
            buf[off + 3] = 255;
        }
    }
}

/// Снять экран: медленно и только когда не тащат круг.
fn grab() void {
    if (state.bits == null or state.bg == null or state.area.width == 0) return;
    const out = state.bits.?[0..frameSize()];
    const screen = c.GetDC(null);
    defer _ = c.ReleaseDC(null, screen);
    _ = c.SetStretchBltMode(state.mem_dc, halftone);
    _ = c.SetBrushOrgEx(state.mem_dc, 0, 0, null);
    _ = c.StretchBlt(
        state.mem_dc,
        0,
        0,
        state.frame_w,
        state.frame_h,
        screen,
        state.area.x,
        state.area.y,
        @intCast(state.area.width),
        @intCast(state.area.height),
        c.SRCCOPY,
    );
    maskSelf(out);
    @memcpy(state.bg.?, out);
}

/// Собрать кадр: чистый снимок, поверх круг. Без снимка экрана — быстро.
fn compose() void {
    if (state.bits == null or state.bg == null) return;
    const out = state.bits.?[0..frameSize()];
    @memcpy(out, state.bg.?);

    const at = place();
    const scaled = bubble.Placement{
        .x = @intFromFloat(@as(f32, @floatFromInt(at.x)) * state.scale),
        .y = @intFromFloat(@as(f32, @floatFromInt(at.y)) * state.scale),
        .diameter = @intFromFloat(@as(f32, @floatFromInt(at.diameter)) * state.scale),
    };
    if (scaled.diameter < 8) return;
    if (state.cam) |cam| {
        if (cam.begin()) |f| {
            defer cam.unlock();
            bubble.draw(out, @intCast(state.frame_w * 4), @intCast(state.frame_w), @intCast(state.frame_h), f.pixels, f.width, f.height, f.stride, scaled, state.style);
            return;
        }
    }
    var fake = [_]u8{0} ** (8 * 8 * 4);
    for (0..64) |i| {
        fake[i * 4 + 0] = 58;
        fake[i * 4 + 1] = 58;
        fake[i * 4 + 2] = 62;
        fake[i * 4 + 3] = 255;
    }
    bubble.draw(out, @intCast(state.frame_w * 4), @intCast(state.frame_w), @intCast(state.frame_h), fake[0..], 8, 8, 8 * 4, scaled, .{ .border = state.style.border, .mirror = false });
}

fn frameRect(hwnd: c.HWND) c.RECT {
    var client: c.RECT = undefined;
    _ = c.GetClientRect(hwnd, &client);
    const cw = client.right - client.left;
    const ch = client.bottom - client.top;
    const fw = state.frame_w;
    const fh = state.frame_h;
    if (fw <= 0 or fh <= 0) return .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
    const x = @max(@divTrunc(cw - fw, 2), 0);
    const y = @max(@divTrunc(ch - fh, 2), 0);
    return .{ .left = x, .top = y, .right = x + fw, .bottom = y + fh };
}

fn paint(hwnd: c.HWND) void {
    var ps: c.PAINTSTRUCT = undefined;
    const dc = c.BeginPaint(hwnd, &ps);
    defer _ = c.EndPaint(hwnd, &ps);
    var client: c.RECT = undefined;
    if (c.GetClientRect(hwnd, &client) == 0) return;
    const w = client.right - client.left;
    const h = client.bottom - client.top;
    if (w <= 0 or h <= 0) return;

    // Двойная буферизация: фон и кадр собираются в памяти и на экран
    // уходят одним BitBlt. Иначе между заливкой фона и кадром глаз
    // ловит вспышку — то самое «моргание».
    const mem = c.CreateCompatibleDC(dc);
    if (mem == null) return;
    defer _ = c.DeleteDC(mem);
    const bmp = c.CreateCompatibleBitmap(dc, w, h);
    if (bmp == null) return;
    defer _ = c.DeleteObject(@ptrCast(bmp));
    const old_bmp = c.SelectObject(mem, @ptrCast(bmp));
    defer _ = c.SelectObject(mem, old_bmp);

    const bg = c.CreateSolidBrush(rgb(28, 28, 32));
    _ = c.FillRect(mem, &client, bg);
    _ = c.DeleteObject(bg);
    if (state.bits != null) {
        const fr = frameRect(hwnd);
        _ = c.BitBlt(mem, fr.left, fr.top, fr.right - fr.left, fr.bottom - fr.top, state.mem_dc, 0, 0, c.SRCCOPY);
    }
    _ = c.BitBlt(dc, 0, 0, w, h, mem, 0, 0, c.SRCCOPY);
}

fn rgb(r: u32, g: u32, b: u32) c.COLORREF {
    return @intCast(r | (g << 8) | (b << 16));
}

/// Где курсор в рабочей части окна. Берём у системы, а не из сообщения:
/// при перетаскивании окно едет под мышью, и координаты из `lParam`
/// успевают устареть — от этого кружок и «прыгал».
fn cursorInClient(hwnd: c.HWND) ?struct { x: i32, y: i32 } {
    var at: c.POINT = undefined;
    if (c.GetCursorPos(&at) == 0) return null;
    if (c.ScreenToClient(hwnd, &at) == 0) return null;
    return .{ .x = at.x, .y = at.y };
}

fn clientToArea(hwnd: c.HWND, mx: i32, my: i32) ?struct { x: i32, y: i32 } {
    const fr = frameRect(hwnd);
    if (mx < fr.left or my < fr.top or mx >= fr.right or my >= fr.bottom) return null;
    const fx = @as(f32, @floatFromInt(mx - fr.left));
    const fy = @as(f32, @floatFromInt(my - fr.top));
    return .{
        .x = @intFromFloat(fx / state.scale),
        .y = @intFromFloat(fy / state.scale),
    };
}

const Hit = struct { near_rim: bool, inside: bool };

fn hitCircle(hwnd: c.HWND, mx: i32, my: i32) Hit {
    const at = place();
    const p = clientToArea(hwnd, mx, my) orelse return .{ .near_rim = false, .inside = false };
    const cx = at.x + @as(i32, @intCast(at.diameter / 2));
    const cy = at.y + @as(i32, @intCast(at.diameter / 2));
    const r: f64 = @floatFromInt(at.diameter / 2);
    const dx: f64 = @floatFromInt(p.x - cx);
    const dy: f64 = @floatFromInt(p.y - cy);
    const d = @sqrt(dx * dx + dy * dy);
    return .{ .near_rim = @abs(d - r) <= @as(f64, @floatFromInt(rim)), .inside = d <= r };
}

fn wndProc(hwnd: c.HWND, msg: c.UINT, wp: c.WPARAM, lp: c.LPARAM) callconv(.winapi) c.LRESULT {
    switch (msg) {
        c.WM_TIMER => {
            if (state.mode != .none) {
                compose();
            } else {
                grab();
                compose();
                _ = c.InvalidateRect(hwnd, null, 0);
            }
            return 0;
        },
        c.WM_PAINT => {
            paint(hwnd);
            return 0;
        },
        c.WM_ERASEBKGND => return 1,
        c.WM_LBUTTONDOWN => {
            const cpos = cursorInClient(hwnd) orelse return 0;
            const mx = cpos.x;
            const my = cpos.y;
            const h = hitCircle(hwnd, mx, my);
            const at = place();
            const p = clientToArea(hwnd, mx, my) orelse return 0;
            if (h.near_rim) {
                state.mode = .resize;
                state.resizing = true;
                state.resize_cx = at.x + @as(i32, @intCast(at.diameter / 2));
                state.resize_cy = at.y + @as(i32, @intCast(at.diameter / 2));
            } else if (h.inside) {
                state.mode = .move;
                state.drag_dx = p.x - at.x;
                state.drag_dy = p.y - at.y;
            } else return 0;
            _ = c.SetCapture(hwnd);
            return 0;
        },
        c.WM_MOUSEMOVE => {
            const cpos = cursorInClient(hwnd) orelse return 0;
            const mx = cpos.x;
            const my = cpos.y;
            if (state.mode == .none) {
                var tr: c.TRACKMOUSEEVENT = .{
                    .cbSize = @sizeOf(c.TRACKMOUSEEVENT),
                    .dwFlags = c.TME_LEAVE,
                    .hwndTrack = hwnd,
                    .dwHoverTime = 0,
                };
                _ = c.TrackMouseEvent(&tr);
                return 0;
            }
            const p = clientToArea(hwnd, mx, my) orelse return 0;
            if (state.mode == .move) {
                const at = place();
                const d: i32 = @intCast(at.diameter);
                const max_x = @max(@as(i32, @intCast(state.area.width)) - d, 0);
                const max_y = @max(@as(i32, @intCast(state.area.height)) - d, 0);
                const nx = std.math.clamp(p.x - state.drag_dx, 0, max_x);
                const ny = std.math.clamp(p.y - state.drag_dy, 0, max_y);
                state.view.fx = @divTrunc(nx * 1000, @as(i32, @intCast(state.area.width)));
                state.view.fy = @divTrunc(ny * 1000, @as(i32, @intCast(state.area.height)));
            } else {
                const dx: f64 = @floatFromInt(p.x - state.resize_cx);
                const dy: f64 = @floatFromInt(p.y - state.resize_cy);
                const dist = @sqrt(dx * dx + dy * dy);
                const pct = (dist * 2.0) * 100.0 / @as(f64, @floatFromInt(state.area.height));
                state.view.size_pct = @intFromFloat(std.math.clamp(@round(pct), 5, bubble.max_size_pct));
            }
            compose();
            _ = c.InvalidateRect(hwnd, null, 0);
            return 0;
        },
        c.WM_LBUTTONUP => {
            if (state.mode == .none) return 0;
            const was = state.mode;
            state.mode = .none;
            state.resizing = false;
            _ = c.ReleaseCapture();
            if (was == .move) {
                moved_fx = state.view.fx;
                moved_fy = state.view.fy;
                if (state.owner) |owner| _ = c.PostMessageW(owner, wm_moved, 0, 0);
            } else {
                resized_pct = state.view.size_pct;
                if (state.owner) |owner| _ = c.PostMessageW(owner, wm_resized, resized_pct, 0);
            }
            _ = c.InvalidateRect(hwnd, null, 0);
            return 0;
        },
        c.WM_MOUSELEAVE => {
            _ = setCursorById(loadCursorById(null, idc_arrow));
            return 0;
        },
        c.WM_SETCURSOR => {
            var at: c.POINT = undefined;
            _ = c.GetCursorPos(&at);
            var client = at;
            _ = c.ScreenToClient(hwnd, &client);
            const h = hitCircle(hwnd, client.x, client.y);
            if (h.near_rim) {
                _ = setCursorById(loadCursorById(null, idc_sizewe));
                return 1;
            }
            if (h.inside) {
                _ = setCursorById(loadCursorById(null, idc_hand));
                return 1;
            }
            return c.DefWindowProcW(hwnd, msg, wp, lp);
        },
        c.WM_RBUTTONUP, c.WM_CLOSE => {
            _ = c.ShowWindow(hwnd, c.SW_HIDE);
            _ = c.KillTimer(hwnd, timer_id);
            stopCamera();
            if (state.owner) |owner| _ = c.PostMessageW(owner, wm_closed, 0, 0);
            return 0;
        },
        else => {},
    }
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

const idc_arrow = 32512;
const idc_hand = 32649;
const idc_sizewe = 32644;
const loadCursorById = @extern(
    *const fn (?*anyopaque, usize) callconv(.winapi) ?*anyopaque,
    .{ .name = "LoadCursorW" },
);
/// Курсор — не адрес, а номер в таблице ядра: приводить его к указателю
/// с проверкой выравнивания нельзя (на этом программа падала).
const setCursorById = @extern(
    *const fn (?*anyopaque) callconv(.winapi) ?*anyopaque,
    .{ .name = "SetCursor" },
);

fn stopCamera() void {
    if (state.cam) |cam| {
        cam.deinit();
        state.cam = null;
    }
}

fn startCamera(view: View) void {
    const same = if (state.cam) |cam|
        std.mem.eql(u8, cam.deviceId(), view.device_id) and state.cam_w == view.cam_w and state.cam_h == view.cam_h
    else
        false;
    if (same) return;
    stopCamera();
    state.cam_w = view.cam_w;
    state.cam_h = view.cam_h;
    state.cam = camera.Capture.start(std.heap.page_allocator, view.device_id, .{
        .width = view.cam_w,
        .height = view.cam_h,
    }) catch null;
}

fn viewSig(view: View) u64 {
    var hasher = std.hash.Wyhash.init(0);
    hasher.update(std.mem.asBytes(&view.area));
    hasher.update(std.mem.asBytes(&view.cam_w));
    hasher.update(std.mem.asBytes(&view.cam_h));
    hasher.update(std.mem.asBytes(&view.size_pct));
    hasher.update(std.mem.asBytes(&view.margin_pct));
    hasher.update(std.mem.asBytes(&view.fx));
    hasher.update(std.mem.asBytes(&view.fy));
    hasher.update(std.mem.asBytes(&view.mirror));
    hasher.update(std.mem.asBytes(&view.border));
    hasher.update(std.mem.asBytes(&view.corner));
    hasher.update(view.device_id);
    return hasher.final();
}

/// Показать окно черновика или обновить уже открытое.
pub fn open(owner: c.HWND, view: View) void {
    if (builtin.os.tag != .windows) return;
    if (view.area.width == 0 or view.area.height == 0) return;
    // Пока круг тащат, чужие «обновления» вида игнорируем: иначе строка
    // состояния с прежними настройками возвращала бы его на место — то
    // самое дёрганье.
    if (state.mode != .none) return;

    state.view = view;
    state.owner = owner;
    state.area = view.area;
    state.style = .{ .border = view.border, .mirror = view.mirror };

    if (state.hwnd != null and c.IsWindowVisible(state.hwnd) != 0) {
        const sig = viewSig(view);
        if (sig == state.sig) return;
        state.sig = sig;
    }

    var fw: i32 = @intCast(view.area.width);
    var fh: i32 = @intCast(view.area.height);
    if (fw > max_frame_w) {
        fh = @divTrunc(fh * max_frame_w, fw);
        fw = max_frame_w;
    }
    if (fw < 160) {
        fh = @divTrunc(fh * 160, fw);
        fw = 160;
    }
    if (fh < 90) {
        fw = @divTrunc(fw * 90, fh);
        fh = 90;
    }
    state.scale = @as(f32, @floatFromInt(fw)) / @as(f32, @floatFromInt(view.area.width));

    if (state.hwnd == null) {
        if (!createWindow(owner, fw, fh)) return;
    }
    setTitle(state.hwnd, view.title);
    if (!makeSurface(fw, fh)) return;

    startCamera(view);
    grab();
    compose();

    var outer = c.RECT{ .left = 0, .top = 0, .right = fw, .bottom = fh };
    _ = c.AdjustWindowRectEx(&outer, c.WS_OVERLAPPEDWINDOW & ~c.WS_THICKFRAME, 0, c.WS_EX_TOOLWINDOW);
    _ = c.SetWindowPos(state.hwnd, null, 0, 0, outer.right - outer.left, outer.bottom - outer.top, c.SWP_NOMOVE | c.SWP_NOZORDER | c.SWP_NOACTIVATE);
    if (c.IsWindowVisible(state.hwnd) == 0) {
        _ = c.ShowWindow(state.hwnd, c.SW_SHOWNOACTIVATE);
        _ = c.SetTimer(state.hwnd, timer_id, tick_ms, null);
    }
    _ = c.InvalidateRect(state.hwnd, null, 0);
}

/// Закрыть черновик и отпустить камеру. Поток не ждём: он сам закончит.
pub fn close() void {
    if (builtin.os.tag != .windows) return;
    stopCamera();
    if (state.hwnd) |hwnd| {
        _ = c.KillTimer(hwnd, timer_id);
        _ = c.ShowWindow(hwnd, c.SW_HIDE);
    }
    state.mode = .none;
}

pub fn isOpen() bool {
    if (state.hwnd == null) return false;
    return c.IsWindowVisible(state.hwnd) != 0;
}

fn createWindow(owner: c.HWND, fw: i32, fh: i32) bool {
    const hinst: c.HINSTANCE = @ptrCast(c.GetModuleHandleW(null));
    var wc = std.mem.zeroes(c.WNDCLASSEXW);
    wc.cbSize = @sizeOf(c.WNDCLASSEXW);
    wc.lpfnWndProc = wndProc;
    wc.hInstance = hinst;
    wc.hbrBackground = null;
    wc.lpszClassName = wide(class_name);
    _ = c.RegisterClassExW(&wc);

    var outer = c.RECT{ .left = 0, .top = 0, .right = fw, .bottom = fh };
    _ = c.AdjustWindowRectEx(&outer, c.WS_OVERLAPPEDWINDOW & ~c.WS_THICKFRAME, 0, c.WS_EX_TOOLWINDOW);

    state.hwnd = c.CreateWindowExW(
        c.WS_EX_TOOLWINDOW,
        wide(class_name),
        wide(""),
        c.WS_OVERLAPPEDWINDOW & ~c.WS_MAXIMIZEBOX & ~c.WS_THICKFRAME,
        c.CW_USEDEFAULT,
        c.CW_USEDEFAULT,
        outer.right - outer.left,
        outer.bottom - outer.top,
        owner,
        null,
        hinst,
        null,
    );
    if (state.hwnd == null) return false;
    _ = c.SetTimer(state.hwnd, timer_id, tick_ms, null);
    return true;
}
