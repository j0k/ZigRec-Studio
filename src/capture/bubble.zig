//! Кружок с веб-камеры поверх кадра записи.
//!
//! Задача #196. В подкастах и на записях экрана лицо показывают кружком
//! в углу: он не закрывает работу, но видно, кто говорит. Здесь — только
//! арифметика: где встанет круг, что из кадра камеры в него попадёт и как
//! оно ляжет на пиксели экрана. Сама камера — в `camera.zig`, а место
//! кружка в записи — в движке.
//!
//! Почему отдельный модуль, а не пара функций в движке: ошибка здесь не
//! роняет запись, а тихо портит все кадры — круг уезжает за край, лицо
//! растягивается, край крошится лесенкой. Такое замечают уже в готовом
//! видео, поэтому правила (размер, место, обрезка, зеркало) вынесены
//! в чистые функции и проверяются тестами по пикселям.
const std = @import("std");

/// Меньше этого круг не рисуем: в области 640x360 двадцать два процента —
/// это 79 точек, и лица в них уже не разобрать. Круг остаётся читаемым
/// даже на маленькой записи, пусть и занимает больше места, чем просили.
pub const min_diameter: u32 = 96;
/// Потолок размера: сто процентов высоты кадра — круг может занять кадр
/// целиком. Ограничение только по ширине кадра: круг шире кадра не влезает.
pub const max_size_pct: u8 = 100;
/// Отступ по умолчанию: три процента высоты кадра.
pub const default_margin_pct: u8 = 3;
/// Размер по умолчанию: двадцать два процента высоты кадра.
/// Для 1080p это 237 точек — видно лицо и не жалко экрана.
pub const default_size_pct: u8 = 22;
/// Толщина обводки по умолчанию.
pub const default_border: u32 = 3;

/// В каком углу стоит круг.
pub const Corner = enum {
    bottom_right,
    bottom_left,
    top_right,
    top_left,

    pub fn code(self: Corner) []const u8 {
        return switch (self) {
            .bottom_right => "br",
            .bottom_left => "bl",
            .top_right => "tr",
            .top_left => "tl",
        };
    }

    pub fn parse(text: []const u8) ?Corner {
        if (std.mem.eql(u8, text, "br")) return .bottom_right;
        if (std.mem.eql(u8, text, "bl")) return .bottom_left;
        if (std.mem.eql(u8, text, "tr")) return .top_right;
        if (std.mem.eql(u8, text, "tl")) return .top_left;
        return null;
    }

    pub fn label(self: Corner) []const u8 {
        return switch (self) {
            .bottom_right => "правый нижний",
            .bottom_left => "левый нижний",
            .top_right => "правый верхний",
            .top_left => "левый верхний",
        };
    }
};

/// Где в кадре стоит круг: левый верхний угол квадрата и его сторона.
pub const Placement = struct {
    x: i32,
    y: i32,
    diameter: u32,

    pub fn radius(self: Placement) u32 {
        return self.diameter / 2;
    }

    pub fn centerX(self: Placement) i32 {
        return self.x + @as(i32, @intCast(self.diameter / 2));
    }

    pub fn centerY(self: Placement) i32 {
        return self.y + @as(i32, @intCast(self.diameter / 2));
    }
};

/// Как рисовать: обводка, зеркало и мягкий край.
pub const Style = struct {
    /// Толщина обводки в точках. Ноль — круга без каймы.
    border: u32 = default_border,
    /// Цвет обводки, BGRA. Светлая: на тёмных обоях видно, на светлых —
    /// тоже, потому что между ней и фоном остаётся один полутон.
    border_color: [4]u8 = .{ 255, 255, 255, 255 },
    /// Зеркалить по горизонтали: в камере человек видит себя как в зеркале,
    /// и в записи ждёт того же. Отражённое лицо читается привычнее.
    mirror: bool = true,
    /// Ширина мягкого края в точках. Один пиксель убирает лесенку по кругу;
    /// больше — круг начинает «плыть».
    feather: f32 = 1.0,
};

/// Диаметр круга для кадра высотой `frame_h`.
///
/// Процент — от высоты: она задаёт масштаб картинки, и круг в половину
/// высоты выглядит одинаково крупным и в 720p, и в 4K. Слишком маленький
/// кадр поднимает круг до `min_diameter`, но не больше самого кадра.
pub fn diameterFor(frame_w: u32, frame_h: u32, size_pct: u8) u32 {
    if (frame_w == 0 or frame_h == 0) return 0;
    const pct = std.math.clamp(size_pct, 1, max_size_pct);
    const wanted = @as(u64, frame_h) * pct / 100;
    const floor = @min(@as(u64, min_diameter), @min(frame_w, frame_h));
    const d = std.math.clamp(wanted, floor, @as(u64, frame_w));
    return @intCast(d);
}

/// Куда встанет круг: угол, отступ в процентах высоты, размер в процентах.
///
/// Отступ — тоже от высоты, а не от ширины: на широком мониторе отступ
/// в процентах ширины выглядел бы вдвое больше, чем по вертикали.
pub fn layout(frame_w: u32, frame_h: u32, size_pct: u8, margin_pct: u8, corner: Corner) Placement {
    const d = diameterFor(frame_w, frame_h, size_pct);
    const margin = @as(u32, frame_h) * @as(u32, std.math.clamp(margin_pct, 0, 25)) / 100;
    const w: i32 = @intCast(frame_w);
    const h: i32 = @intCast(frame_h);
    const side: i32 = @intCast(d);
    const gap: i32 = @intCast(margin);
    var x: i32 = switch (corner) {
        .bottom_right, .top_right => w - side - gap,
        .bottom_left, .top_left => gap,
    };
    var y: i32 = switch (corner) {
        .bottom_right, .bottom_left => h - side - gap,
        .top_right, .top_left => gap,
    };
    // Кадр меньше круга с отступом: прижимаем к краю, но за кадр не пускаем.
    x = std.math.clamp(x, 0, @max(w - side, 0));
    y = std.math.clamp(y, 0, @max(h - side, 0));
    return .{ .x = x, .y = y, .diameter = d };
}

fn coverage(edge: f32, d: f32) f32 {
    return std.math.clamp(edge - d + 0.5, 0, 1);
}

fn mix(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

fn clampByte(v: f32) u8 {
    // Приведение к целому в Zig отбрасывает дробь, а нам нужно округление:
    // половина вверх и есть округление для положительных. Ни `@round`
    // (вызов libm), ни `@floor` (отдельная команда) тут не нужны.
    const shifted = std.math.clamp(v, 0, 255) + 0.5;
    return @intFromFloat(shifted);
}

/// Взять точку из кадра камеры с линейным усреднением соседей.
fn sample(src: []const u8, stride: usize, w: u32, h: u32, fx: f32, fy: f32) [4]f32 {
    const max_x: f32 = @floatFromInt(w -% 1);
    const max_y: f32 = @floatFromInt(h -% 1);
    const x = std.math.clamp(fx, 0, max_x);
    const y = std.math.clamp(fy, 0, max_y);
    const x0: u32 = @intFromFloat(@floor(x));
    const y0: u32 = @intFromFloat(@floor(y));
    const x1: u32 = @min(x0 + 1, w - 1);
    const y1: u32 = @min(y0 + 1, h - 1);
    const tx = x - @as(f32, @floatFromInt(x0));
    const ty = y - @as(f32, @floatFromInt(y0));

    const Px = struct {
        fn at(buf: []const u8, st: usize, xx: u32, yy: u32) [4]f32 {
            const off = @as(usize, yy) * st + @as(usize, xx) * 4;
            if (off + 4 > buf.len) return .{ 0, 0, 0, 255 };
            return .{
                @floatFromInt(buf[off + 0]),
                @floatFromInt(buf[off + 1]),
                @floatFromInt(buf[off + 2]),
                @floatFromInt(buf[off + 3]),
            };
        }
    };

    const a = Px.at(src, stride, x0, y0);
    const b = Px.at(src, stride, x1, y0);
    const cc = Px.at(src, stride, x0, y1);
    const dd = Px.at(src, stride, x1, y1);

    var out: [4]f32 = undefined;
    for (0..4) |i| {
        const top = mix(a[i], b[i], tx);
        const bottom = mix(cc[i], dd[i], tx);
        out[i] = mix(top, bottom, ty);
    }
    return out;
}

/// Нарисовать круг с камерой в кадр BGRA.
///
/// `dst` — кадр записи (BGRA, сверху вниз), `src` — кадр камеры (BGRA).
/// Из кадра камеры берётся квадрат по центру: человек в кадре обычно
/// посередине, а растягивать 16:9 в круг — значит сделать лицо плоским.
pub fn draw(
    dst: []u8,
    dst_stride: usize,
    dst_w: u32,
    dst_h: u32,
    src: []const u8,
    src_w: u32,
    src_h: u32,
    src_stride: usize,
    at: Placement,
    style: Style,
) void {
    if (at.diameter < 3 or src_w == 0 or src_h == 0) return;
    if (src.len < src_stride * src_h or dst.len < dst_stride * dst_h) return;

    const r = @as(f32, @floatFromInt(at.diameter)) / 2;
    const cx = @as(f32, @floatFromInt(at.centerX()));
    const cy = @as(f32, @floatFromInt(at.centerY()));
    const border = @min(@as(f32, @floatFromInt(style.border)), r - 1);
    const inner = r - border;
    // Масштаб: сколько точек камеры приходится на точку кадра.
    const crop: f32 = @floatFromInt(@min(src_w, src_h));
    const scale = crop / @as(f32, @floatFromInt(at.diameter));
    const ccx: f32 = @as(f32, @floatFromInt(src_w)) / 2;
    const ccy: f32 = @as(f32, @floatFromInt(src_h)) / 2;
    const feather = @max(style.feather, 0.001);

    const reach: i32 = @intFromFloat(@ceil(r + 1));
    const left = std.math.clamp(at.centerX() - reach, 0, @as(i32, @intCast(dst_w)));
    const right = std.math.clamp(at.centerX() + reach, 0, @as(i32, @intCast(dst_w)));
    const top = std.math.clamp(at.centerY() - reach, 0, @as(i32, @intCast(dst_h)));
    const bottom = std.math.clamp(at.centerY() + reach, 0, @as(i32, @intCast(dst_h)));

    // Границы без корня: внутри этого радиуса камера лежит наверняка,
    // снаружи — заведомо нет. Корень и мягкий край нужны только полоске
    // в пару точек по краю, а не сорока тысячам точек середины.
    const outer_edge = r + 0.5;
    const solid_edge = @max(inner - feather, 0);
    const outer2 = outer_edge * outer_edge;
    const solid2 = solid_edge * solid_edge;

    var py: i32 = top;
    while (py < bottom) : (py += 1) {
        const dy = @as(f32, @floatFromInt(py)) + 0.5 - cy;
        const dy2 = dy * dy;
        var px: i32 = left;
        while (px < right) : (px += 1) {
            const dx = @as(f32, @floatFromInt(px)) + 0.5 - cx;
            const dist2 = dx * dx + dy2;
            if (dist2 > outer2) continue;

            const off = @as(usize, @intCast(py)) * dst_stride + @as(usize, @intCast(px)) * 4;
            if (off + 4 > dst.len) continue;

            // Середина круга: камера непрозрачна, обводки нет — сразу
            // смешиваем с кадром, без корня и без двух веток на точку.
            var color: [4]f32 = .{
                @floatFromInt(style.border_color[0]),
                @floatFromInt(style.border_color[1]),
                @floatFromInt(style.border_color[2]),
                255,
            };
            var alpha: f32 = 1;
            if (dist2 <= solid2) {
                const u = if (style.mirror) -dx else dx;
                const sampled = sample(src, src_stride, src_w, src_h, ccx + u * scale, ccy + dy * scale);
                color[0] = sampled[0];
                color[1] = sampled[1];
                color[2] = sampled[2];
            } else {
                const dist = @sqrt(dist2);
                alpha = coverage(r, dist);
                if (alpha <= 0) continue;
                if (dist < inner) {
                    const cam = std.math.clamp((inner - dist) / feather, 0, 1);
                    const u = if (style.mirror) -dx else dx;
                    const sampled = sample(src, src_stride, src_w, src_h, ccx + u * scale, ccy + dy * scale);
                    for (0..3) |i| color[i] = mix(color[i], sampled[i], cam);
                }
            }

            for (0..3) |i| {
                const under = @as(f32, @floatFromInt(dst[off + i]));
                dst[off + i] = clampByte(mix(under, color[i], alpha));
            }
            dst[off + 3] = 255;
        }
    }
}

/// Нарисовать круг как самостоятельную картинку с прозрачными углами.
///
/// Нужен для превью на рабочем столе: окно слоёное, и всё, что вне круга,
/// должно быть прозрачным, а не закрашенным фоном. Цвет внутри круга
/// записывается **умноженным на альфу** — так Windows ждёт от слоёного
/// окна (`UpdateLayeredWindow` с `AC_SRC_ALPHA`), иначе край светится.
pub fn renderCircle(
    dst: []u8,
    side: u32,
    src: []const u8,
    src_w: u32,
    src_h: u32,
    src_stride: usize,
    style: Style,
) void {
    if (side < 3 or src_w == 0 or src_h == 0) return;
    if (dst.len < @as(usize, side) * side * 4) return;

    const r = @as(f32, @floatFromInt(side)) / 2;
    const cxf = r;
    const cyf = r;
    const border = @min(@as(f32, @floatFromInt(style.border)), r - 1);
    const inner = r - border;
    const crop: f32 = @floatFromInt(@min(src_w, src_h));
    const scale = crop / @as(f32, @floatFromInt(side));
    const ccx: f32 = @as(f32, @floatFromInt(src_w)) / 2;
    const ccy: f32 = @as(f32, @floatFromInt(src_h)) / 2;
    const feather = @max(style.feather, 0.001);

    var py: u32 = 0;
    while (py < side) : (py += 1) {
        const dy = @as(f32, @floatFromInt(py)) + 0.5 - cyf;
        const dy2 = dy * dy;
        var px: u32 = 0;
        while (px < side) : (px += 1) {
            const off = (@as(usize, py) * side + px) * 4;
            const dx = @as(f32, @floatFromInt(px)) + 0.5 - cxf;
            const dist = @sqrt(dx * dx + dy2);
            const alpha = coverage(r, dist);
            if (alpha <= 0) {
                @memset(dst[off..][0..4], 0);
                continue;
            }

            var color: [4]f32 = .{
                @floatFromInt(style.border_color[0]),
                @floatFromInt(style.border_color[1]),
                @floatFromInt(style.border_color[2]),
                255,
            };
            if (dist < inner) {
                const cam = std.math.clamp((inner - dist) / feather, 0, 1);
                const u = if (style.mirror) -dx else dx;
                const sampled = sample(src, src_stride, src_w, src_h, ccx + u * scale, ccy + dy * scale);
                for (0..3) |i| color[i] = mix(color[i], sampled[i], cam);
            }

            for (0..3) |i| dst[off + i] = clampByte(color[i] * alpha);
            dst[off + 3] = clampByte(255 * alpha);
        }
    }
}

test "круг с прозрачными углами: вне круга альфа нулевая" {
    var src = [_]u8{0} ** (64 * 64 * 4);
    for (0..64 * 64) |i| {
        src[i * 4 + 1] = 200;
        src[i * 4 + 3] = 255;
    }
    var dst = [_]u8{0xAA} ** (100 * 100 * 4);
    renderCircle(dst[0..], 100, src[0..], 64, 64, 64 * 4, .{ .border = 3, .mirror = false });

    // Угол квадрата — вне круга: прозрачно, и мусор не остался.
    try std.testing.expectEqual(@as(u8, 0), dst[3]);
    try std.testing.expectEqual(@as(u8, 0), dst[0]);
    // Центр — камера, непрозрачно.
    const middle = (50 * 100 + 50) * 4;
    try std.testing.expectEqual(@as(u8, 255), dst[middle + 3]);
    try std.testing.expect(dst[middle + 1] > 180);
}

test "цвет в слоёном окне умножен на альфу" {
    var src = [_]u8{0} ** (32 * 32 * 4);
    for (0..32 * 32) |i| {
        src[i * 4 + 2] = 200;
        src[i * 4 + 3] = 255;
    }
    var dst = [_]u8{0} ** (80 * 80 * 4);
    renderCircle(dst[0..], 80, src[0..], 32, 32, 32 * 4, .{ .border = 0, .mirror = false });

    // Ни один канал не может быть ярче альфы: иначе край круга светится.
    var i: usize = 0;
    while (i < 80 * 80) : (i += 1) {
        const a: u16 = dst[i * 4 + 3];
        try std.testing.expect(@as(u16, dst[i * 4 + 0]) <= a + 1);
        try std.testing.expect(@as(u16, dst[i * 4 + 1]) <= a + 1);
        try std.testing.expect(@as(u16, dst[i * 4 + 2]) <= a + 1);
    }
}

test "диаметр считается от высоты и не вырождается" {
    try std.testing.expectEqual(@as(u32, 237), diameterFor(1920, 1080, 22));
    // Маленькая область: процент дал бы 79, но круг не должен исчезать.
    try std.testing.expectEqual(@as(u32, min_diameter), diameterFor(640, 360, 22));
    // Кадр меньше минимума: круг не может быть больше кадра.
    try std.testing.expectEqual(@as(u32, 80), diameterFor(80, 80, 22));
    // Проценты за пределами разумного подрезаются, а не ломают арифметику.
    // Девяносто девять процентов — это 1069 точек в кадре 1080p: чуть меньше
    // кадра, но не больше его ширины.
    try std.testing.expectEqual(@as(u32, 1069), diameterFor(1920, 1080, 99));
    try std.testing.expectEqual(@as(u32, 1080), diameterFor(1920, 1080, 100));
    // Даже один процент не даёт точку: снизу круг держится за `min_diameter`.
    try std.testing.expectEqual(@as(u32, min_diameter), diameterFor(1920, 1080, 1));
}

test "круг встаёт в каждый угол на своё место" {
    const br = layout(1920, 1080, 22, 3, .bottom_right);
    try std.testing.expectEqual(@as(i32, 1651), br.x);
    try std.testing.expectEqual(@as(i32, 811), br.y);
    try std.testing.expectEqual(@as(u32, 237), br.diameter);

    const bl = layout(1920, 1080, 22, 3, .bottom_left);
    try std.testing.expectEqual(@as(i32, 32), bl.x);
    try std.testing.expectEqual(@as(i32, 811), bl.y);

    const tr = layout(1920, 1080, 22, 3, .top_right);
    try std.testing.expectEqual(@as(i32, 1651), tr.x);
    try std.testing.expectEqual(@as(i32, 32), tr.y);

    const tl = layout(1920, 1080, 22, 3, .top_left);
    try std.testing.expectEqual(@as(i32, 32), tl.x);
    try std.testing.expectEqual(@as(i32, 32), tl.y);
}

test "отступ и размер не вываливают круг за кадр" {
    const small = layout(300, 200, 40, 25, .bottom_right);
    try std.testing.expect(small.x >= 0 and small.y >= 0);
    try std.testing.expectEqual(@as(i32, 250), small.x + @as(i32, @intCast(small.diameter)));
    try std.testing.expectEqual(@as(i32, 150), small.y + @as(i32, @intCast(small.diameter)));

    const big = layout(100, 60, 40, 0, .top_left);
    try std.testing.expectEqual(@as(i32, 0), big.x);
    try std.testing.expectEqual(@as(i32, 0), big.y);
    try std.testing.expectEqual(@as(u32, 60), big.diameter);
}

test "углы читаются и пишутся одинаково" {
    for ([_]Corner{ .bottom_right, .bottom_left, .top_right, .top_left }) |corner| {
        try std.testing.expectEqual(corner, Corner.parse(corner.code()).?);
    }
    try std.testing.expectEqual(@as(?Corner, null), Corner.parse("cc"));
}

test "центр круга закрашивается цветом камеры" {
    var dst = [_]u8{0} ** (160 * 160 * 4);
    var src = [_]u8{0} ** (160 * 160 * 4);
    for (0..160 * 160) |i| {
        src[i * 4 + 0] = 10; // B
        src[i * 4 + 1] = 200; // G
        src[i * 4 + 2] = 30; // R
        src[i * 4 + 3] = 255;
    }
    const at = Placement{ .x = 20, .y = 20, .diameter = 120 };
    draw(dst[0..], 160 * 4, 160, 160, src[0..], 160, 160, 160 * 4, at, .{ .mirror = false });

    const middle = (100 * 160 + 100) * 4;
    try std.testing.expectEqual(@as(u8, 10), dst[middle + 0]);
    try std.testing.expectEqual(@as(u8, 200), dst[middle + 1]);
    try std.testing.expectEqual(@as(u8, 30), dst[middle + 2]);
}

test "за углом круга кадр остаётся нетронутым" {
    var dst = [_]u8{7} ** (200 * 200 * 4);
    var src = [_]u8{255} ** (200 * 200 * 4);
    const at = Placement{ .x = 20, .y = 20, .diameter = 100 };
    draw(dst[0..], 200 * 4, 200, 200, src[0..], 200, 200, 200 * 4, at, .{});
    // Левый верхний угол квадрата — вне круга.
    try std.testing.expectEqual(@as(u8, 7), dst[(20 * 200 + 20) * 4]);
    // И далеко от круга тоже.
    try std.testing.expectEqual(@as(u8, 7), dst[(190 * 200 + 190) * 4]);
    // А центр — уже камера.
    try std.testing.expect(dst[(70 * 200 + 70) * 4] > 200);
}

test "обводка видна по краю круга" {
    var dst = [_]u8{0} ** (200 * 200 * 4);
    var src = [_]u8{0} ** (200 * 200 * 4);
    for (0..200 * 200) |i| src[i * 4 + 3] = 255;
    const at = Placement{ .x = 20, .y = 20, .diameter = 100 };
    draw(dst[0..], 200 * 4, 200, 200, src[0..], 200, 200, 200 * 4, at, .{ .border = 4 });
    // Точка на радиус чуть внутри края, по горизонтали от центра.
    const px: usize = 20 + 50 + 47;
    const off = (70 * 200 + px) * 4;
    try std.testing.expect(dst[off] > 100);
}

test "зеркало меняет местами половины кадра" {
    var dst = [_]u8{0} ** (100 * 100 * 4);
    var src = [_]u8{0} ** (100 * 100 * 4);
    // Левая половина красная, правая — синяя.
    for (0..100) |y| {
        for (0..100) |x| {
            const off = (y * 100 + x) * 4;
            src[off + 2] = if (x < 50) 220 else 10; // R
            src[off + 0] = if (x < 50) 10 else 220; // B
            src[off + 3] = 255;
        }
    }
    const at = Placement{ .x = 10, .y = 10, .diameter = 80 };
    draw(dst[0..], 400, 100, 100, src[0..], 100, 100, 400, at, .{ .mirror = true, .border = 0 });
    // Левее центра — то, что было справа: синее.
    const left = (50 * 100 + 30) * 4;
    try std.testing.expect(dst[left + 0] > 150 and dst[left + 2] < 60);
    // Правее — красное.
    const right = (50 * 100 + 70) * 4;
    try std.testing.expect(dst[right + 2] > 150 and dst[right + 0] < 60);
}

test "круг занимает примерно свою площадь" {
    var dst = [_]u8{0} ** (120 * 120 * 4);
    var src = [_]u8{0} ** (120 * 120 * 4);
    for (0..120 * 120) |i| {
        src[i * 4] = 255;
        src[i * 4 + 3] = 255;
    }
    const at = Placement{ .x = 10, .y = 10, .diameter = 100 };
    draw(dst[0..], 120 * 4, 120, 120, src[0..], 120, 120, 120 * 4, at, .{ .border = 0 });
    var touched: u32 = 0;
    for (0..120 * 120) |i| {
        if (dst[i * 4] != 0) touched += 1;
    }
    const square = @as(f64, 3.14159265358979) * 50 * 50;
    const got: f64 = @floatFromInt(touched);
    try std.testing.expect(got > square * 0.97 and got < square * 1.03);
}
