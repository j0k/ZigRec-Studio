//! Окно пульта управления съёмкой.
//!
//! Задача #73. Маленькое окно поверх всех: время, стоп, пауза и здоровье
//! записи. Появляется вместе с записью и исчезает с ней — держать пульт
//! при выключенной записи незачем.
//!
//! **Не крадёт ввод.** `WS_EX_NOACTIVATE`: щёлкнул мимо — работаешь дальше,
//! и запись не прерывается оттого, что пульт перехватил клавиатуру.
//!
//! **Не попадает в собственную запись.** Куда встать, решает `remote.zig`
//! чистым счётом; здесь только показ.
//!
//! Что делать по нажатию, окно не знает: оно посылает сообщение окну записи.
//! Иначе пульту пришлось бы знать про рекордер, а это не его дело.
const std = @import("std");
const builtin = @import("builtin");
const win32 = @import("../win32.zig");
const c = win32.c;
const remote = @import("remote.zig");
const lang = @import("../lang.zig");

/// Что нажали на пульте. Уходит окну записи сообщением `wm_remote`.
pub const Press = enum(usize) {
    stop = 1,
    pause = 2,
    /// Показать или спрятать круг с собой на экране.
    web = 3,
};

/// Сообщение окну записи: на пульте нажали кнопку.
pub const wm_remote = c.WM_APP + 5;

const class_name = "ZigRecRemote";

var hwnd: c.HWND = null;
/// Круг «себя» сейчас на экране: по этому горит кнопка камеры.
var web_live: bool = true;
/// Кому докладывать о нажатиях.
var owner: c.HWND = null;
/// За ручку взялись и тащат пульт. Пока это так, на ручке горит подсказка:
/// человек должен видеть, что взялся именно за неё, а не промахнулся.
var dragging: bool = false;
/// Насколько точка захвата отстоит от левого верхнего угла пульта. Держим
/// её, чтобы пульт не прыгнул под курсор в первый же миг.
var drag_dx: i32 = 0;
var drag_dy: i32 = 0;

/// Номера курсоров Windows; не менялись с девяностых, а `MAKEINTRESOURCE`
/// в значениях переводит не всякий транслятор — пишем числом.
const idc_arrow = 32512;
const idc_sizeall = 32646;

/// Дескриптор курсора — номер в таблице ядра, а не адрес: приводить его
/// к указателю Zig нельзя (та же ловушка, что с курсорами редактора).
const loadCursorById = @extern(
    *const fn (?*anyopaque, usize) callconv(.winapi) ?*anyopaque,
    .{ .name = "LoadCursorW" },
);
const setCursorRaw = @extern(
    *const fn (?*anyopaque) callconv(.winapi) ?*anyopaque,
    .{ .name = "SetCursor" },
);

fn setCursor(id: usize) void {
    _ = setCursorRaw(loadCursorById(null, id));
}

/// Что показывать прямо сейчас. Обновляется окном записи по таймеру.
var shown = struct {
    elapsed_ns: u64 = 0,
    frames: u64 = 0,
    dropped: u64 = 0,
    /// Размер кадра, который пишется. Ноль — ещё не знаем, покажем без него.
    area_w: u32 = 0,
    area_h: u32 = 0,
    state: remote.State = .recording,
    /// Пульт в кадре: записывают весь экран.
    in_frame: bool = false,
    /// Уровень звука, 0..1. Меньше нуля — звука нет вовсе.
    level: f32 = -1,
}{};

/// Где кнопки внутри пульта. Считает `remote.zig` — там это проверяется
/// тестом, а здесь проверялось бы глазом.
fn winRect(r: remote.Rect) c.RECT {
    return .{ .left = r.x, .top = r.y, .right = r.right(), .bottom = r.bottom() };
}

fn stopRect() c.RECT {
    return winRect(remote.stopButton());
}

fn pauseRect() c.RECT {
    return winRect(remote.pauseButton());
}

fn hit(what: c.RECT, x: i32, y: i32) bool {
    return x >= what.left and x < what.right and y >= what.top and y < what.bottom;
}

/// Показать пульт. `area` — что снимаем, в координатах рабочего стола.
pub fn show(to: c.HWND, screen: remote.Rect, area: remote.Rect, whole_screen: bool) void {
    if (builtin.os.tag != .windows) return;
    hide();

    owner = to;
    const spot = remote.place(screen, area, whole_screen);
    shown.in_frame = spot.in_frame;
    dragging = false;

    const hinst: c.HINSTANCE = @ptrCast(c.GetModuleHandleW(null));
    var wc = std.mem.zeroes(c.WNDCLASSEXW);
    wc.cbSize = @sizeOf(c.WNDCLASSEXW);
    wc.lpfnWndProc = wndProc;
    wc.hInstance = hinst;
    wc.lpszClassName = std.unicode.utf8ToUtf16LeStringLiteral(class_name);
    wc.hbrBackground = null; // рисуем сами, в буфере
    _ = c.RegisterClassExW(&wc);

    hwnd = c.CreateWindowExW(
        c.WS_EX_TOPMOST | c.WS_EX_TOOLWINDOW | c.WS_EX_NOACTIVATE,
        std.unicode.utf8ToUtf16LeStringLiteral(class_name),
        lang.tw("Пульт"),
        c.WS_POPUP | c.WS_BORDER,
        spot.at.x,
        spot.at.y,
        spot.at.w,
        spot.at.h,
        null,
        null,
        hinst,
        null,
    );
    if (hwnd == null) return;
    _ = c.ShowWindow(hwnd, c.SW_SHOWNOACTIVATE);
}

pub fn hide() void {
    if (builtin.os.tag != .windows or hwnd == null) return;
    _ = c.DestroyWindow(hwnd);
    hwnd = null;
}

pub fn visible() bool {
    return hwnd != null;
}

/// Переставить пульт под новую область, не пересоздавая окно.
///
/// Нужна при перетаскивании области: пересоздание на каждой точке движения
/// мелькало бы и сбрасывало состояние. Размер пульта не меняется.
pub fn reposition(screen: remote.Rect, area: remote.Rect, whole_screen: bool) void {
    if (builtin.os.tag != .windows or hwnd == null) return;
    const spot = remote.place(screen, area, whole_screen);
    shown.in_frame = spot.in_frame;
    _ = c.SetWindowPos(
        hwnd,
        null,
        spot.at.x,
        spot.at.y,
        0,
        0,
        c.SWP_NOSIZE | c.SWP_NOZORDER | c.SWP_NOACTIVATE,
    );
    _ = c.InvalidateRect(hwnd, null, 0);
}

/// Попадает ли пульт в кадр.
pub fn inFrame() bool {
    return hwnd != null and shown.in_frame;
}

/// Обновить показания. Зовётся окном записи по своему таймеру.
pub fn update(elapsed_ns: u64, frames: u64, dropped: u64, area_w: u32, area_h: u32, paused: bool, level: f32, web_on: bool) void {
    web_live = web_on;
    if (hwnd == null) return;
    shown.elapsed_ns = elapsed_ns;
    shown.frames = frames;
    shown.dropped = dropped;
    shown.area_w = area_w;
    shown.area_h = area_h;
    shown.state = if (paused) .paused else .recording;
    shown.level = level;
    _ = c.InvalidateRect(hwnd, null, 0);
}

fn wndProc(window: c.HWND, msg: c.UINT, wp: c.WPARAM, lp: c.LPARAM) callconv(.winapi) c.LRESULT {
    switch (msg) {
        c.WM_PAINT => {
            var ps: c.PAINTSTRUCT = undefined;
            const dc = c.BeginPaint(window, &ps);
            paintBuffered(window, dc);
            _ = c.EndPaint(window, &ps);
            return 0;
        },
        c.WM_ERASEBKGND => return 1,
        c.WM_LBUTTONDOWN => {
            const x = loWord(lp);
            const y = hiWord(lp);
            if (hit(stopRect(), x, y)) {
                tell(.stop);
                return 0;
            }
            if (hit(pauseRect(), x, y)) {
                tell(.pause);
                return 0;
            }
            if (hit(winRect(remote.webButton()), x, y)) {
                tell(.web);
                return 0;
            }
            if (remote.gripHolds(x, y)) {
                // Взялись за ручку — тащим сами, а не отдаём окно системе:
                // из своего цикла видно, когда ручку отпустили, и всё это
                // время на ней горит подсказка.
                dragging = true;
                var at: c.POINT = undefined;
                var where: c.RECT = undefined;
                if (c.GetCursorPos(&at) != 0 and c.GetWindowRect(window, &where) != 0) {
                    drag_dx = at.x - where.left;
                    drag_dy = at.y - where.top;
                } else {
                    drag_dx = x;
                    drag_dy = y;
                }
                _ = c.SetCapture(window);
                _ = c.InvalidateRect(window, null, 0);
                return 0;
            }
            // Мимо кнопок и ручки — тянем пульт за любое место: заголовка
            // у него нет, и отнимать у людей привычку незачем.
            _ = c.ReleaseCapture();
            _ = c.SendMessageW(window, c.WM_NCLBUTTONDOWN, c.HTCAPTION, 0);
            return 0;
        },
        c.WM_MOUSEMOVE => {
            if (!dragging) return 0;
            var at: c.POINT = undefined;
            if (c.GetCursorPos(&at) == 0) return 0;
            _ = c.SetWindowPos(
                window,
                null,
                at.x - drag_dx,
                at.y - drag_dy,
                0,
                0,
                c.SWP_NOSIZE | c.SWP_NOZORDER | c.SWP_NOACTIVATE,
            );
            return 0;
        },
        c.WM_LBUTTONUP => {
            if (!dragging) return 0;
            dragging = false;
            _ = c.ReleaseCapture();
            _ = c.InvalidateRect(window, null, 0);
            return 0;
        },
        c.WM_SETCURSOR => {
            // Над ручкой — курсор «двигать»: по нему видно, что за неё берутся,
            // а не щёлкают.
            var at: c.POINT = undefined;
            var where: c.RECT = undefined;
            if (c.GetCursorPos(&at) != 0 and c.GetWindowRect(window, &where) != 0 and
                remote.gripHolds(at.x - where.left, at.y - where.top))
            {
                setCursor(idc_sizeall);
                return 1;
            }
        },
        c.WM_DESTROY => {
            hwnd = null;
            dragging = false;
            return 0;
        },
        else => {},
    }
    return c.DefWindowProcW(window, msg, wp, lp);
}

fn tell(what: Press) void {
    if (owner == null) return;
    _ = c.PostMessageW(owner, wm_remote, @intFromEnum(what), 0);
}

fn loWord(lp: c.LPARAM) i32 {
    return @as(i16, @bitCast(@as(u16, @truncate(@as(usize, @bitCast(lp))))));
}

fn hiWord(lp: c.LPARAM) i32 {
    return @as(i16, @bitCast(@as(u16, @truncate(@as(usize, @bitCast(lp)) >> 16))));
}

fn paintBuffered(window: c.HWND, dc: c.HDC) void {
    var rect: c.RECT = undefined;
    if (c.GetClientRect(window, &rect) == 0) return;
    const w = rect.right;
    const h = rect.bottom;
    if (w <= 0 or h <= 0) return;

    const mem = c.CreateCompatibleDC(dc);
    if (mem == null) return paint(dc, w, h);
    defer _ = c.DeleteDC(mem);
    const bmp = c.CreateCompatibleBitmap(dc, w, h);
    if (bmp == null) return paint(dc, w, h);
    defer _ = c.DeleteObject(@ptrCast(bmp));
    const old = c.SelectObject(mem, @ptrCast(bmp));
    defer _ = c.SelectObject(mem, old);

    paint(mem, w, h);
    _ = c.BitBlt(dc, 0, 0, w, h, mem, 0, 0, c.SRCCOPY);
}

fn paint(dc: c.HDC, w: i32, h: i32) void {
    fill(dc, .{ .left = 0, .top = 0, .right = w, .bottom = h }, 0x00303030);

    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);
    _ = c.SetBkMode(dc, c.TRANSPARENT);

    // Красная точка: то же, чем помечают запись везде.
    const dot: c.COLORREF = if (shown.state == .paused) 0x00808080 else 0x003030E0;
    fill(dc, .{ .left = 12, .top = 16, .right = 26, .bottom = 30 }, dot);

    var buf: [64]u8 = undefined;
    text(dc, 34, 12, remote.timeText(&buf, shown.elapsed_ns), 0x00FFFFFF);

    // Размер кадра — справа на строке со временем. Пока размер неизвестен
    // (ноль), не пишем ничего: пустое место лучше «0×0».
    if (shown.area_w > 0 and shown.area_h > 0) {
        var size_buf: [32]u8 = undefined;
        const size = remote.sizeText(&size_buf, shown.area_w, shown.area_h);
        var size_wide: [32]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&size_wide, size) catch 0;
        const at = remote.sizeAt();
        // Прижимаем к правому краю: ширина числа меняется, а край — нет.
        var extent: c.SIZE = std.mem.zeroes(c.SIZE);
        _ = c.GetTextExtentPoint32W(dc, @ptrCast(&size_wide), @intCast(n), &extent);
        text(dc, at.right() - extent.cx, at.y, size, 0x00FFFFFF);
    }

    var health: [64]u8 = undefined;
    const hpos = remote.healthAt();
    // Пока тащат, вместо здоровья — подсказка: число кадров на ходу всё
    // равно не прочтут, а видеть, что взялся за ручку, надо.
    const health_line = if (dragging)
        remote.gripHint()
    else
        remote.healthText(&health, shown.frames, shown.dropped);
    text(dc, hpos.x, hpos.y, health_line, if (dragging) 0x0060C0FF else 0x00B0B0B0);

    if (shown.in_frame) {
        const note = remote.noteAt();
        text(dc, note.x, note.y, remote.inFrameNote(), 0x0060A0F0);
    } else if (shown.level >= 0) {
        // Полоска уровня: видно, что звук идёт, не вслушиваясь.
        const cap = remote.levelCaption();
        text(dc, cap.x, cap.y, lang.t("звук"), 0x00808080);
        // Кнопка «видеть себя»: пиктограмма камеры, горит — круг на экране.
        const wb = remote.webButton();
        fill(dc, .{ .left = wb.x, .top = wb.y, .right = wb.right(), .bottom = wb.bottom() }, if (web_live) 0x00405040 else 0x00383838);
        fill(dc, .{ .left = wb.x + 6, .top = wb.y + 7, .right = wb.x + 17, .bottom = wb.y + 15 }, if (web_live) 0x00FFFFFF else 0x00909090);
        fill(dc, .{ .left = wb.x + 9, .top = wb.y + 9, .right = wb.x + 13, .bottom = wb.y + 13 }, if (web_live) 0x00405040 else 0x00383838);
        const bar = remote.levelBar();
        const lit: i32 = @intFromFloat(@min(shown.level, 1.0) * @as(f32, @floatFromInt(bar.w)));
        fill(dc, winRect(bar), 0x00202020);
        if (lit > 0) fill(dc, winRect(.{ .x = bar.x, .y = bar.y, .w = lit, .h = bar.h }), 0x0040C040);
    }

    drawGrip(dc);

    button(dc, remote.stopButton(), .stop, remote.stopLabel());
    button(dc, remote.pauseButton(), remote.pauseIcon(shown.state), remote.pauseLabel(shown.state));
}

/// Ручка, за которую пульт тянут целиком.
///
/// Рисуется крапом из девяти точек: так она читается ручкой, а не кнопкой.
/// Пока за неё держатся, поле светлеет — обратная связь на сам захват,
/// а не только на то, что окно поехало.
fn drawGrip(dc: c.HDC) void {
    const g = remote.gripRect();
    var box = winRect(g);
    fill(dc, box, if (dragging) 0x00707070 else 0x00404040);
    const frame = c.CreateSolidBrush(0x00909090);
    defer _ = c.DeleteObject(@ptrCast(frame));
    _ = c.FrameRect(dc, &box, frame);

    const dot: c.COLORREF = if (dragging) 0x00FFFFFF else 0x00C8C8C8;
    var row: i32 = 0;
    while (row < 3) : (row += 1) {
        var col: i32 = 0;
        while (col < 3) : (col += 1) {
            const px = g.x + @divTrunc(g.w, 2) - 6 + col * 6;
            const py = g.y + @divTrunc(g.h, 2) - 6 + row * 6;
            fill(dc, .{ .left = px, .top = py, .right = px + 3, .bottom = py + 3 }, dot);
        }
    }
}

/// Влезла ли подпись в отведённое ей место и есть ли она в шрифте.
pub const Fit = struct {
    label: []const u8 = "",
    /// Сколько точек нужно подписи.
    need: i32 = 0,
    /// Сколько точек ей отведено.
    have: i32 = 0,
    /// Знак, которого в шрифте не оказалось. Ноль — все на месте.
    ///
    /// Отсутствующий знак не ломает ни вёрстку, ни замер: он рисуется
    /// пустым квадратиком ровно той же ширины. Увидеть это можно только
    /// глазами — или спросив у шрифта, что мы и делаем.
    missing: u21 = 0,

    pub fn fits(self: Fit) bool {
        return self.need <= self.have and self.missing == 0;
    }
};

pub const label_count = 7;

/// Буферы для строк, которые меряются. Живут не на стеке: `Fit` держит срезы,
/// а стенд читает их уже после возврата из `measureLabels`.
var measured_health_buf: [72]u8 = undefined;
var measured_size_buf: [32]u8 = undefined;

/// Померить подписи кнопок тем шрифтом, которым они рисуются.
///
/// Ширину кнопки мы считаем прикидкой «столько-то точек на букву»: в чистом
/// счёте взять неоткуда настоящий шрифт. Прикидка может разойтись с делом —
/// на другом языке системы, при другом масштабе экрана, — и разойдётся она
/// молча: подпись просто обрежется. Поэтому здесь спрашиваем у самой Windows.
pub fn measureLabels(out: *[label_count]Fit) []const Fit {
    const dc = c.CreateCompatibleDC(null);
    if (dc == null) return out[0..0];
    defer _ = c.DeleteDC(dc);

    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);

    // Строку о кадре меряем в заведомо длинном случае: она тоже рисуется
    // без обрезки и так же молча уедет за край пульта.
    const health = remote.healthText(&measured_health_buf, 999_999, 999);
    const size_label = remote.sizeText(&measured_size_buf, 3840, 2160);

    const items = [label_count]struct { label: []const u8, room: i32 }{
        .{ .label = remote.stopLabel(), .room = remote.labelRoom(remote.stopButton()) },
        .{ .label = remote.pauseLabel(.recording), .room = remote.labelRoom(remote.pauseButton()) },
        // Подпись меняется на ходу: мерить надо обе, а не ту, что видна сейчас.
        .{ .label = remote.pauseLabel(.paused), .room = remote.labelRoom(remote.pauseButton()) },
        // Строка о кадре рисуется без обрезки и молча уедет за край пульта.
        .{ .label = remote.inFrameNote(), .room = remote.noteAt().w },
        .{ .label = health, .room = remote.healthAt().w },
        .{ .label = size_label, .room = remote.sizeAt().w },
        // Подсказка ручки занимает ту же строку, что и здоровье (#194).
        .{ .label = remote.gripHint(), .room = remote.healthAt().w },
    };

    for (items, 0..) |it, i| {
        var wide: [128]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&wide, it.label) catch 0;
        var size: c.SIZE = std.mem.zeroes(c.SIZE);
        _ = c.GetTextExtentPoint32W(dc, @ptrCast(&wide), @intCast(n), &size);
        out[i] = .{
            .label = it.label,
            .need = size.cx,
            .have = it.room,
            .missing = missingGlyph(dc, wide[0..n], it.label),
        };
    }
    return out[0..label_count];
}

/// Знак, которого заведомо нет ни в одном шрифте: область частного
/// использования шестнадцатой плоскости. Нужен, чтобы проверить саму
/// проверку — молчаливо зелёная проверка хуже её отсутствия.
pub const absent_probe = "\u{10FFFD}";

/// Спросить у шрифта про произвольную строку. Ноль — все знаки на месте.
pub fn probeMissing(what: []const u8) u21 {
    const dc = c.CreateCompatibleDC(null);
    if (dc == null) return 0;
    defer _ = c.DeleteDC(dc);

    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);

    var wide: [128]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide, what) catch return 0;
    return missingGlyph(dc, wide[0..n], what);
}

/// Первый знак подписи, которого нет в шрифте. Ноль — все на месте.
fn missingGlyph(dc: c.HDC, wide: []const u16, label: []const u8) u21 {
    var glyphs: [128]u16 = undefined;
    const got = c.GetGlyphIndicesW(dc, @ptrCast(wide.ptr), @intCast(wide.len), &glyphs, c.GGI_MARK_NONEXISTING_GLYPHS);
    if (got == c.GDI_ERROR) return 0;

    for (glyphs[0..wide.len], 0..) |g, i| {
        if (g != 0xFFFF) continue;
        // Нашли дырку в шрифте. Назовём знак так, как он записан у нас,
        // а не суррогатной половинкой из UTF-16.
        var view = std.unicode.Utf8View.init(label) catch return '?';
        var it = view.iterator();
        var seen: usize = 0;
        while (it.nextCodepoint()) |cp| {
            if (seen >= i) return cp;
            seen += if (cp > 0xFFFF) 2 else 1;
        }
        return '?';
    }
    return 0;
}

fn button(dc: c.HDC, at: remote.Rect, icon: remote.Icon, label: []const u8) void {
    fill(dc, winRect(at), 0x00484848);
    var edge = winRect(at);
    const frame = c.CreateSolidBrush(0x00707070);
    defer _ = c.DeleteObject(@ptrCast(frame));
    _ = c.FrameRect(dc, &edge, frame);
    drawIcon(dc, icon, remote.iconAt(at));
    text(dc, remote.labelX(at), at.y + 8, label, 0x00FFFFFF);
}

/// Значки рисуем сами: в системном шрифте нет ни ⏸, ни ▶, и вместо них
/// на кнопке оказывается пустой квадратик.
fn drawIcon(dc: c.HDC, icon: remote.Icon, at: remote.Rect) void {
    const white: c.COLORREF = 0x00FFFFFF;
    switch (icon) {
        .stop => fill(dc, winRect(at), white),
        .pause => {
            // Две черты с просветом ровно посередине.
            const bar = @divTrunc(at.w - 2, 3);
            fill(dc, winRect(.{ .x = at.x, .y = at.y, .w = bar, .h = at.h }), white);
            fill(dc, winRect(.{ .x = at.right() - bar, .y = at.y, .w = bar, .h = at.h }), white);
        },
        .play => {
            // Треугольник строками: так не нужны ни кисть, ни перо.
            var i: i32 = 0;
            while (i < at.h) : (i += 1) {
                const from_edge = if (i < @divTrunc(at.h, 2)) i else at.h - 1 - i;
                const w = @min(at.w, (from_edge + 1) * 2);
                fill(dc, winRect(.{ .x = at.x, .y = at.y + i, .w = w, .h = 1 }), white);
            }
        },
    }
}

fn fill(dc: c.HDC, box: c.RECT, color: c.COLORREF) void {
    const brush = c.CreateSolidBrush(color);
    defer _ = c.DeleteObject(@ptrCast(brush));
    var r = box;
    _ = c.FillRect(dc, &r, brush);
}

fn text(dc: c.HDC, x: i32, y: i32, what: []const u8, color: c.COLORREF) void {
    var wide: [128]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide, what) catch return;
    _ = c.SetTextColor(dc, color);
    _ = c.TextOutW(dc, x, y, @ptrCast(&wide), @intCast(n));
}
