//! Кружок с камерой поверх экрана во время записи.
//!
//! Окну задан `WDA_EXCLUDEFROMCAPTURE`: система показывает его на экране, но
//! не отдаёт ни захвату экрана, ни «Ножницам». Поэтому человек видит себя
//! там, где круг окажется в файле, а в самом файле круг рисует движок —
//! двойного круга не бывает.
const std = @import("std");
const builtin = @import("builtin");
const win32 = @import("../win32.zig");
const c = win32.c;
const bubble = @import("bubble.zig");

const class_name = "ZigRecLiveBubble";
const wda_exclude_from_capture: c.DWORD = 0x00000011;

const State = struct {
    hwnd: c.HWND = null,
    mem_dc: c.HDC = null,
    bmp: c.HBITMAP = null,
    bits: ?[*]u8 = null,
    side: u32 = 0,
    x: i32 = 0,
    y: i32 = 0,
    style: bubble.Style = .{},
};

var state: State = .{};

fn wide(comptime s: []const u8) [:0]const u16 {
    return std.unicode.utf8ToUtf16LeStringLiteral(s);
}

const setWindowPosZ = @extern(
    *const fn (c.HWND, usize, i32, i32, i32, i32, c.UINT) callconv(.winapi) c.BOOL,
    .{ .name = "SetWindowPos" },
);
const hwnd_topmost: usize = @bitCast(@as(isize, -1));

fn dropSurface() void {
    if (state.bmp != null) {
        _ = c.DeleteObject(@ptrCast(state.bmp));
        state.bmp = null;
    }
    if (state.mem_dc != null) {
        _ = c.DeleteDC(state.mem_dc);
        state.mem_dc = null;
    }
    state.bits = null;
    state.side = 0;
}

fn makeSurface(side: u32) bool {
    if (side < 16 or side > 2048) return false;
    if (state.side == side and state.bmp != null) return true;
    dropSurface();
    state.mem_dc = c.CreateCompatibleDC(null);
    if (state.mem_dc == null) return false;
    var info = std.mem.zeroes(c.BITMAPINFO);
    info.bmiHeader.biSize = @sizeOf(c.BITMAPINFOHEADER);
    info.bmiHeader.biWidth = @intCast(side);
    info.bmiHeader.biHeight = -@as(c.LONG, @intCast(side));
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
    state.side = side;
    return true;
}

fn ensureWindow() bool {
    if (state.hwnd != null) return true;
    const hinst: c.HINSTANCE = @ptrCast(c.GetModuleHandleW(null));
    var wc = std.mem.zeroes(c.WNDCLASSEXW);
    wc.cbSize = @sizeOf(c.WNDCLASSEXW);
    wc.lpfnWndProc = wndProc;
    wc.hInstance = hinst;
    wc.lpszClassName = wide(class_name);
    _ = c.RegisterClassExW(&wc);
    state.hwnd = c.CreateWindowExW(
        c.WS_EX_TOPMOST | c.WS_EX_LAYERED | c.WS_EX_TRANSPARENT | c.WS_EX_TOOLWINDOW | c.WS_EX_NOACTIVATE,
        wide(class_name),
        wide("ZigRec"),
        c.WS_POPUP,
        0,
        0,
        0,
        0,
        null,
        null,
        hinst,
        null,
    );
    if (state.hwnd == null) return false;
    // Главное: экран показывает, захват — нет.
    _ = c.SetWindowDisplayAffinity(state.hwnd, wda_exclude_from_capture);
    return true;
}

fn wndProc(hwnd: c.HWND, msg: c.UINT, wp: c.WPARAM, lp: c.LPARAM) callconv(.winapi) c.LRESULT {
    if (msg == c.WM_NCHITTEST) return -1; // сквозь него работают мышью
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

/// Показать круг в точке (`x`,`y`) рабочего стола.
pub fn show(x: i32, y: i32, side: u32, style: bubble.Style) void {
    if (builtin.os.tag != .windows) return;
    if (!ensureWindow()) return;
    if (!makeSurface(side)) return;
    state.x = x;
    state.y = y;
    state.style = style;
    _ = setWindowPosZ(state.hwnd, hwnd_topmost, x, y, @intCast(side), @intCast(side), c.SWP_NOACTIVATE | c.SWP_SHOWWINDOW);
    _ = c.ShowWindow(state.hwnd, c.SW_SHOWNOACTIVATE);
}

/// Обновить картинку: кадр камеры (BGRA) целиком, круг вырежется сам.
pub fn update(pixels: []const u8, w: u32, h: u32, stride: usize) void {
    if (state.bits == null or w == 0 or h == 0) return;
    const dst = state.bits.?[0 .. @as(usize, state.side) * state.side * 4];
    bubble.renderCircle(dst, state.side, pixels, w, h, stride, state.style);
    var to = c.POINT{ .x = state.x, .y = state.y };
    var size = c.SIZE{ .cx = @intCast(state.side), .cy = @intCast(state.side) };
    var from = c.POINT{ .x = 0, .y = 0 };
    var blend = c.BLENDFUNCTION{
        .BlendOp = c.AC_SRC_OVER,
        .BlendFlags = 0,
        .SourceConstantAlpha = 255,
        .AlphaFormat = c.AC_SRC_ALPHA,
    };
    const screen = c.GetDC(null);
    defer _ = c.ReleaseDC(null, screen);
    _ = c.UpdateLayeredWindow(state.hwnd, screen, &to, &size, state.mem_dc, &from, 0, &blend, c.ULW_ALPHA);
}

pub fn hide() void {
    if (builtin.os.tag != .windows) return;
    if (state.hwnd) |hwnd| _ = c.ShowWindow(hwnd, c.SW_HIDE);
}

pub fn visible() bool {
    if (state.hwnd == null) return false;
    return c.IsWindowVisible(state.hwnd) != 0;
}

pub fn close() void {
    hide();
    dropSurface();
    if (state.hwnd) |hwnd| {
        _ = c.DestroyWindow(hwnd);
        state.hwnd = null;
    }
}
