//! Движок записи: захват, курсор, кодирование, пауза.
//!
//! Задачи #18 и #19. Раньше цикл записи жил прямо в командной строке; окну он
//! нужен таким же, но управляемым извне и работающим в своём потоке, иначе
//! окно перестаёт отзываться на время записи.
//!
//! Пауза не рвёт файл. Кадры во время паузы просто не берутся, а время
//! простоя вычитается из меток: иначе в готовом видео получится дыра длиной
//! в паузу, где ничего не происходит.
const std = @import("std");
const builtin = @import("builtin");
const win32 = @import("../win32.zig");
const capture = @import("../capture/capture.zig");
const capture_types = @import("../capture/capture_types.zig");
const cursor = @import("../capture/cursor.zig");
const camera = @import("../capture/camera.zig");
const bubble = @import("../capture/bubble.zig");
const pan = @import("../capture/pan.zig");
const pace = @import("../capture/pace.zig");
const events = @import("../file/events.zig");
const event_tap = @import("../capture/event_tap.zig");
const annotations = @import("../edit/annotations.zig");
const encode = @import("../file/encode.zig");
const source = @import("../capture/source.zig");
const mp4 = @import("../file/mp4.zig");
const audio = @import("../sound/audio.zig");
const errors = @import("../errors.zig");
const lang = @import("../lang.zig");
const build_options = @import("build_options");

pub const Rect = capture_types.Rect;

pub const State = enum {
    idle,
    recording,
    paused,
    stopping,

    pub fn label(self: State) []const u8 {
        return switch (self) {
            .idle => lang.t("готов"),
            .recording => lang.t("идёт запись"),
            .paused => lang.t("пауза"),
            .stopping => lang.t("останавливаюсь"),
        };
    }
};

pub const Settings = struct {
    fps: u32 = 30,
    /// Путь захвата (#104, WGC из ветки съёмки): авто — DXGI, а если он
    /// молчит, GDI; `wgc` снимает названное окно, даже перекрытое чужими.
    backend: capture.Backend = .auto,
    preset: encode.Preset = .text_ui,
    bitrate_kbps: ?u32 = null,
    gop: u32 = 60,
    cursor: bool = true,
    clicks: bool = true,
    monitor: u32 = 0,
    /// Писать ли звук с микрофона в файл.
    sound: bool = false,
    /// Писать ли системный звук — то, что идёт в колонки.
    system_sound: bool = false,
    /// Микрофон и систему — двумя дорожками, а не одной сведённой.
    separate_sound: bool = false,
    /// Область едет за курсором (#29). Только для записи области:
    /// у монитора ехать некуда, у окна область едет за окном.
    follow: bool = false,
    /// Область или окно поперёк двух мониторов: DXGI дублирует один выход
    /// и такой кусок отдать не может, поэтому снимаем через GDI. Решает окно
    /// заранее (см. `crossMonitor`), чтобы путь не менялся на середине.
    cross_monitor: bool = false,
    /// Какой микрофон брать (#22): номер устройства у Windows. Пусто —
    /// по умолчанию. Массив, а не срез: настройки едут в поток записи
    /// копией и не должны смотреть в чужую память.
    mic_device: [256]u8 = @splat(0),
    mic_device_len: usize = 0,

    /// Кружок с веб-камеры (#196).
    camera: bool = false,
    cam_device: [camera.max_id]u8 = @splat(0),
    cam_device_len: usize = 0,
    cam_size: u8 = bubble.default_size_pct,
    cam_margin: u8 = bubble.default_margin_pct,
    cam_corner: bubble.Corner = .bottom_right,
    cam_mirror: bool = true,
    cam_border: u8 = @intCast(bubble.default_border),
    /// Разрешение камеры: ноль — «авто».
    cam_w: u16 = 0,
    cam_h: u16 = 0,
    /// Где кружок в кадре: тысячные доли ширины и высоты области.
    /// Минус — место по углу кадра, как раньше.
    cam_fx: i32 = -1,
    cam_fy: i32 = -1,

    pub fn camDevice(self: *const Settings) []const u8 {
        return self.cam_device[0..self.cam_device_len];
    }

    pub fn setCamDevice(self: *Settings, id: []const u8) void {
        self.cam_device_len = @min(id.len, self.cam_device.len);
        @memcpy(self.cam_device[0..self.cam_device_len], id[0..self.cam_device_len]);
    }

    pub fn micDevice(self: *const Settings) []const u8 {
        return self.mic_device[0..self.mic_device_len];
    }

    pub fn setMicDevice(self: *Settings, id: []const u8) void {
        self.mic_device_len = @min(id.len, self.mic_device.len);
        @memcpy(self.mic_device[0..self.mic_device_len], id[0..self.mic_device_len]);
    }
};

/// Счёт времени с учётом пауз.
///
/// Вынесено отдельно и покрыто тестами: ошибка здесь не роняет программу,
/// а тихо портит все записи — время в файле разъезжается с тем, что было
/// на экране, и это замечают уже при монтаже.
pub const Clock = struct {
    started_ns: u64 = 0,
    paused_total_ns: u64 = 0,
    paused_at_ns: ?u64 = null,

    pub fn start(self: *Clock, now_ns: u64) void {
        self.* = .{ .started_ns = now_ns };
    }

    pub fn pause(self: *Clock, now_ns: u64) void {
        if (self.paused_at_ns == null) self.paused_at_ns = now_ns;
    }

    pub fn @"resume"(self: *Clock, now_ns: u64) void {
        if (self.paused_at_ns) |at| {
            self.paused_total_ns += now_ns -| at;
            self.paused_at_ns = null;
        }
    }

    pub fn isPaused(self: Clock) bool {
        return self.paused_at_ns != null;
    }

    /// Время кадра от начала записи, без учёта пауз.
    pub fn frameTime(self: Clock, now_ns: u64) u64 {
        return (now_ns -| self.started_ns) -| self.paused_total_ns;
    }

    /// Сколько записано по часам записи (то, что видит человек на таймере).
    pub fn elapsed(self: Clock, now_ns: u64) u64 {
        if (self.paused_at_ns) |at| return (at -| self.started_ns) -| self.paused_total_ns;
        return self.frameTime(now_ns);
    }
};

/// Имя файла по шаблону. `%d` — дата, `%t` — время, `%n` — порядковый номер.
pub fn buildName(buf: []u8, template: []const u8, stamp: DateTime, counter: u32) ![]const u8 {
    var w = std.Io.Writer.fixed(buf);
    var i: usize = 0;
    while (i < template.len) : (i += 1) {
        if (template[i] != '%' or i + 1 >= template.len) {
            try w.writeByte(template[i]);
            continue;
        }
        i += 1;
        switch (template[i]) {
            'd' => try w.print("{d:0>4}-{d:0>2}-{d:0>2}", .{ stamp.year, stamp.month, stamp.day }),
            't' => try w.print("{d:0>2}-{d:0>2}-{d:0>2}", .{ stamp.hour, stamp.minute, stamp.second }),
            'n' => try w.print("{d:0>3}", .{counter}),
            '%' => try w.writeByte('%'),
            else => {
                try w.writeByte('%');
                try w.writeByte(template[i]);
            },
        }
    }
    return w.buffered();
}

pub const DateTime = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,

    pub fn now() DateTime {
        if (builtin.os.tag != .windows) return .{ .year = 2026, .month = 1, .day = 1, .hour = 0, .minute = 0, .second = 0 };
        var st: win32.c.SYSTEMTIME = undefined;
        win32.c.GetLocalTime(&st);
        return .{
            .year = st.wYear,
            .month = @intCast(st.wMonth),
            .day = @intCast(st.wDay),
            .hour = @intCast(st.wHour),
            .minute = @intCast(st.wMinute),
            .second = @intCast(st.wSecond),
        };
    }
};

/// Что показывает окно, пока идёт запись.
pub const Progress = struct {
    state: State = .idle,
    frames: u64 = 0,
    elapsed_ns: u64 = 0,
    dropped: u64 = 0,
    /// Сколько раз время кадра оказалось меньше, чем у предыдущего (#95).
    /// Должен быть ноль. Писатель такую метку принимает молча — разность
    /// времён у него насыщается в ноль и подменяется номинальной
    /// длительностью, — так что без счётчика кадр «из прошлого» ушёл бы в
    /// кодировщик незамеченным. Так было бы после паузы: кадр, снятый потоком
    /// захвата в её начале, дождался бы возобновления, и его время за вычетом
    /// паузы ушло бы назад. От этого `Capturer.flush`; счётчик — сторож.
    time_went_back: u64 = 0,
    /// Звуковых отсчётов ушло в файл.
    audio_samples: u64 = 0,
    /// Сколько отсчётов правка дрейфа вставила и выбросила (#98). На короткой
    /// записи — около нуля; много — значит, время звука и время устройства
    /// считаются по-разному (например, пауза записи попала в одно из них).
    audio_drift_fixed: u64 = 0,
    /// Сколько отсчётов не поместилось в очередь и потеряно (#98).
    audio_lost: u64 = 0,
    /// Звук просили, но он не поднялся: текст причины лежит в `message`.
    sound_failed: bool = false,
    backend: capture.Backend = .auto,
    area: Rect = .{ .width = 0, .height = 0 },
    /// Заполняется, когда запись закончилась сама или с ошибкой.
    message: [256]u8 = @splat(0),
    message_len: usize = 0,

    pub fn message_text(self: *const Progress) []const u8 {
        return self.message[0..self.message_len];
    }
};

/// Запись в своём потоке. Окно только просит начать, приостановить и закончить.
///
/// Общее состояние — атомарные значения, без замка. Замок здесь был бы не
/// только лишним, но и неудобным: в Zig 0.16 `Io.Mutex` требует передавать
/// интерфейс ввода-вывода в каждый захват, а делить нам нужно всего несколько
/// счётчиков и два флага. Текст сообщения публикуется по правилу «сначала
/// байты, потом длина с release»: читатель, увидевший длину, увидит и байты.
pub const Recorder = struct {
    allocator: std.mem.Allocator,
    thread: ?std.Thread = null,

    want_stop: std.atomic.Value(bool) = .init(false),
    want_pause: std.atomic.Value(bool) = .init(false),

    state_raw: std.atomic.Value(u8) = .init(@intFromEnum(State.idle)),
    frames: std.atomic.Value(u64) = .init(0),
    elapsed_ns: std.atomic.Value(u64) = .init(0),
    dropped: std.atomic.Value(u64) = .init(0),
    time_went_back: std.atomic.Value(u64) = .init(0),
    backend_raw: std.atomic.Value(u8) = .init(0),
    area_w: std.atomic.Value(u32) = .init(0),
    area_h: std.atomic.Value(u32) = .init(0),
    /// Где область сейчас: при автопанораме и слежении за окном она едет.
    area_x: std.atomic.Value(i32) = .init(0),
    area_y: std.atomic.Value(i32) = .init(0),
    /// Последний кадр камеры для окна-кружка: человек видит себя на экране,
    /// а в запись это окно не попадает (оно исключено из захвата).
    view_buf: ?[]u8 = null,
    view_w: u32 = 0,
    view_h: u32 = 0,
    view_stride: usize = 0,
    view_lock: std.atomic.Value(bool) = .init(false),
    view_last_ns: u64 = 0,
    /// Куда область просят сдвинуть мышью за углы (#195): окно кладёт сюда
    /// координаты рабочего стола, поток переводит их в координаты кадра.
    want_area_x: std.atomic.Value(i32) = .init(0),
    want_area_y: std.atomic.Value(i32) = .init(0),
    /// Есть ли непринятый сдвиг. Ставится окном, снимается потоком.
    area_move: std.atomic.Value(bool) = .init(false),
    audio_samples: std.atomic.Value(u64) = .init(0),
    audio_drift_fixed: std.atomic.Value(u64) = .init(0),
    audio_lost: std.atomic.Value(u64) = .init(0),
    sound_failed: std.atomic.Value(bool) = .init(false),
    /// Шаблон аннотации, который просят положить в слой (#28): ноль —
    /// ничего, иначе номер шаблона плюс один. Кладёт окно, забирает поток.
    template_pending: std.atomic.Value(u8) = .init(0),
    /// Надпись словами, которую просили положить в слой (#107).
    ///
    /// Слова кладём первыми, длину — последней: поток записи берёт длину
    /// и потому видит либо всю надпись, либо ничего. Наоборот было бы
    /// полстроки в слое событий у того, кто успел прочитать между делом.
    note_text: [events.max_title]u8 = @splat(0),
    note_len: std.atomic.Value(usize) = .init(0),
    note_colour: std.atomic.Value(u8) = .init(0),
    note_ms: std.atomic.Value(u32) = .init(3000),

    message: [256]u8 = @splat(0),
    message_len: std.atomic.Value(usize) = .init(0),

    path_buf: [std.fs.max_path_bytes]u8 = undefined,
    path_len: usize = 0,

    pub fn init(allocator: std.mem.Allocator) Recorder {
        return .{ .allocator = allocator };
    }

    pub fn state(self: *Recorder) State {
        return @enumFromInt(self.state_raw.load(.acquire));
    }

    /// Счётчики звука — наружу, для окна и самопроверок.
    fn publishSound(self: *Recorder, sound: *const audio.Feeder) void {
        self.audio_samples.store(sound.written, .monotonic);
        self.audio_drift_fixed.store(sound.drift_inserted + sound.drift_dropped, .monotonic);
        self.audio_lost.store(sound.dropped(), .monotonic);
    }

    fn setState(self: *Recorder, s: State) void {
        self.state_raw.store(@intFromEnum(s), .release);
    }

    /// Положить шаблон аннотации в слой при следующем кадре.
    pub fn noteTemplate(self: *Recorder, index: usize) void {
        self.template_pending.store(@intCast(index + 1), .release);
    }

    /// Надпись своими словами — то же место в слое, что и у шаблона (#107).
    pub fn noteWords(self: *Recorder, words: []const u8, colour: u8, len_ms: u32) void {
        const n = @min(words.len, self.note_text.len);
        @memcpy(self.note_text[0..n], words[0..n]);
        self.note_colour.store(colour, .monotonic);
        self.note_ms.store(if (len_ms == 0) 3000 else len_ms, .monotonic);
        self.note_len.store(n, .release);
    }

    /// Положить в слой надписи, которые просили: свою и шаблонную (#107).
    ///
    /// Зовётся и с кадром, и без него. Без кадра — потому что просьба
    /// «подпиши сейчас» не должна ждать, пока на экране что-нибудь
    /// шевельнётся: на неподвижном слайде кадров нет минутами, а надпись
    /// нужна там, где о ней попросили.
    fn putNotes(
        self: *Recorder,
        ev: *events.Writer,
        at_ns: u64,
        cursor_at: ?events.Point,
        area_x: i32,
        area_y: i32,
        area_w: u32,
        area_h: u32,
    ) void {
        const words_len = self.note_len.swap(0, .acq_rel);
        const pending = self.template_pending.swap(0, .acq_rel);
        if (words_len == 0 and pending == 0) return;

        const cx: i32 = if (cursor_at) |p| p.x - area_x else @intCast(area_w / 2);
        const cy: i32 = if (cursor_at) |p| p.y - area_y else @intCast(area_h / 2);
        const mx = std.math.clamp(@divTrunc(cx * annotations.per_mille, @as(i32, @intCast(@max(area_w, 1)))), 0, annotations.per_mille);
        const my = std.math.clamp(@divTrunc(cy * annotations.per_mille, @as(i32, @intCast(@max(area_h, 1)))), 0, annotations.per_mille);

        if (words_len > 0) {
            ev.text(at_ns, mx, my, @intCast(self.note_ms.load(.monotonic)), self.note_colour.load(.monotonic), self.note_text[0..words_len]) catch {};
        }
        if (pending > 0 and pending - 1 < annotations.templates.len) {
            const t = annotations.templates[pending - 1];
            ev.text(at_ns, mx, my, 3000, @intFromEnum(t.colour), t.text) catch {};
        }
    }

    /// Пауза названа, а не переключена (#107).
    ///
    /// Кнопка в окне переключает, просьба извне называет состояние: «поставь
    /// на паузу», сказанное дважды, не должно снять паузу.
    pub fn setPause(self: *Recorder, on: bool) void {
        self.want_pause.store(on, .release);
    }

    /// Просили ли паузу. Состояние записи меняется не сразу: поток записи
    /// увидит просьбу на следующем кадре.
    pub fn pauseWanted(self: *Recorder) bool {
        return self.want_pause.load(.acquire);
    }

    pub fn isBusy(self: *Recorder) bool {
        return self.state() != .idle;
    }

    pub const SelfView = struct {
        pixels: []const u8,
        w: u32,
        h: u32,
        stride: usize,
    };

    /// Скопировать последний кадр камеры: по нему окно-кружок рисует
    /// «себя» на экране. Копия под коротким замком — кадр камеры живёт
    /// в своём потоке и может смениться в любой миг.
    pub fn copySelfView(self: *Recorder, dst: []u8) ?SelfView {
        if (self.view_w == 0) return null;
        const need = @as(usize, self.view_w) * @as(usize, self.view_h) * 4;
        if (dst.len < need) return null;
        while (self.view_lock.swap(true, .acquire)) win32.c.Sleep(0);
        defer self.view_lock.store(false, .release);
        if (self.view_w == 0) return null;
        @memcpy(dst[0..need], self.view_buf.?[0..need]);
        return .{ .pixels = dst[0..need], .w = self.view_w, .h = self.view_h, .stride = @as(usize, self.view_w) * 4 };
    }

    fn storeSelfView(self: *Recorder, f: camera.Frame) void {
        const need = @as(usize, f.width) * @as(usize, f.height) * 4;
        if (self.view_buf == null or self.view_buf.?.len < need) {
            if (self.view_buf) |b| self.allocator.free(b);
            self.view_buf = self.allocator.alloc(u8, need) catch null;
            if (self.view_buf == null) return;
        }
        while (self.view_lock.swap(true, .acquire)) win32.c.Sleep(0);
        defer self.view_lock.store(false, .release);
        const dst = self.view_buf.?;
        var row: u32 = 0;
        while (row < f.height) : (row += 1) {
            const from = @as(usize, row) * f.stride;
            const to = @as(usize, row) * @as(usize, f.width) * 4;
            @memcpy(dst[to..][0 .. @as(usize, f.width) * 4], f.pixels[from..][0 .. @as(usize, f.width) * 4]);
        }
        self.view_w = f.width;
        self.view_h = f.height;
        self.view_stride = @as(usize, f.width) * 4;
    }

    pub fn snapshot(self: *Recorder) Progress {
        var p = Progress{
            .state = self.state(),
            .frames = self.frames.load(.monotonic),
            .elapsed_ns = self.elapsed_ns.load(.monotonic),
            .dropped = self.dropped.load(.monotonic),
            .time_went_back = self.time_went_back.load(.monotonic),
            .backend = @enumFromInt(self.backend_raw.load(.monotonic)),
            .area = .{
                .x = self.area_x.load(.monotonic),
                .y = self.area_y.load(.monotonic),
                .width = self.area_w.load(.monotonic),
                .height = self.area_h.load(.monotonic),
            },
            .audio_samples = self.audio_samples.load(.monotonic),
            .audio_drift_fixed = self.audio_drift_fixed.load(.monotonic),
            .audio_lost = self.audio_lost.load(.monotonic),
            .sound_failed = self.sound_failed.load(.monotonic),
        };
        const n = self.message_len.load(.acquire);
        p.message_len = n;
        @memcpy(p.message[0..n], self.message[0..n]);
        return p;
    }

    pub fn start(self: *Recorder, path: []const u8, src: source.Source, settings: Settings) !void {
        if (self.isBusy()) return error.AlreadyRecording;
        if (path.len > self.path_buf.len) return error.PathTooLong;
        @memcpy(self.path_buf[0..path.len], path);
        self.path_len = path.len;

        self.want_stop.store(false, .release);
        self.want_pause.store(false, .release);
        self.frames.store(0, .monotonic);
        self.elapsed_ns.store(0, .monotonic);
        self.dropped.store(0, .monotonic);
        self.time_went_back.store(0, .monotonic);
        self.audio_samples.store(0, .monotonic);
        self.audio_drift_fixed.store(0, .monotonic);
        self.audio_lost.store(0, .monotonic);
        self.sound_failed.store(false, .monotonic);
        self.message_len.store(0, .release);
        self.setState(.recording);

        self.thread = std.Thread.spawn(.{}, run, .{ self, src, settings }) catch |err| {
            self.setState(.idle);
            return err;
        };
    }

    pub fn pause(self: *Recorder) void {
        // Переключает только окно, из одного потока, поэтому чтения и записи
        // достаточно: гонки за флаг тут нет.
        const now = self.want_pause.load(.acquire);
        self.want_pause.store(!now, .release);
    }

    /// Попросить остановиться, не дожидаясь (#102): поток записи закроет
    /// файл сам, а `reap` заберёт его, когда состояние станет `idle`.
    pub fn requestStop(self: *Recorder) void {
        self.want_stop.store(true, .release);
    }

    /// Попросить сдвинуть область записи на время записи (#195).
    ///
    /// `x`/`y` — в координатах рабочего стола, как их видит окно. Размер при
    /// этом не меняется — под него уже заведён кодировщик. Поток переводит
    /// координаты в свои (от начала кадра) и берёт их на ближайшем кадре, так
    /// что запись продолжается без разрыва, а в готовом видео видно, как кадр
    /// сместился.
    ///
    /// `false` — запись не идёт или пишется весь экран: сдвигать нечего.
    pub fn requestAreaMove(self: *Recorder, x: i32, y: i32) bool {
        if (!self.isBusy()) return false;
        if (self.area_w.load(.monotonic) == 0) return false;
        // Байты — раньше флага: поток, увидев флаг, увидит и координаты.
        self.want_area_x.store(x, .monotonic);
        self.want_area_y.store(y, .monotonic);
        self.area_move.store(true, .release);
        return true;
    }

    /// Забрать закончившийся поток. Мгновенно, если запись уже `idle`;
    /// иначе это `join` — ровно то ожидание в потоке окна, из-за которого
    /// окно на «Стоп» переставало отвечать (#102).
    pub fn reap(self: *Recorder) void {
        if (self.thread) |t| {
            t.join();
            self.thread = null;
        }
    }

    /// Остановить и дождаться. Для командной строки и тех, кому окно не
    /// нужно; окно останавливает через `requestStop` + вложенный цикл.
    pub fn stop(self: *Recorder) void {
        self.requestStop();
        self.reap();
    }

    fn setMessage(self: *Recorder, text: []const u8) void {
        const n = @min(text.len, self.message.len);
        @memcpy(self.message[0..n], text[0..n]);
        self.message_len.store(n, .release);
    }

    /// Центр того, что снимаем: по нему DXGI выбирает монитор (#121, #188).
    ///
    /// Монитору точка не нужна — у него уже есть номер выхода. Область и окно
    /// номера не несут, и центр — единственный способ сказать, на каком экране
    /// они лежат. Не удалось прочитать (окно исчезло) — `null`, и путь выберет
    /// DXGI по умолчанию: пусть лучше кадр не тот, чем запись не начнётся.
    fn sourceMonitor(src: source.Source) ?capture.Point {
        const r: Rect = switch (src) {
            .monitor => return null,
            .area => |a| a,
            .window => |h| source.windowArea(h) catch return null,
        };
        return .{
            .x = r.x + @as(i32, @intCast(r.width / 2)),
            .y = r.y + @as(i32, @intCast(r.height / 2)),
        };
    }

    /// Куда встать области после переноса мышью (#195): координаты рабочего
    /// стола переводим в координаты кадра и держим внутри его границ.
    ///
    /// Поток записи ведёт `current` от левого верхнего угла кадра: `resolve`
    /// вычитает начало кадра (`-screen.x, -screen.y`), и `focus` ждёт те же
    /// координаты. Окно же шлёт координаты рабочего стола. На первом мониторе
    /// начало кадра — (0,0), и числа совпадают; на втором они расходятся, и
    /// область уезжала за кадр — `clampTo` схлопывал её в пустой
    /// прямоугольник. Ради этой разницы перевод вынесен в чистую функцию.
    fn areaAt(want_x: i32, want_y: i32, area: Rect, screen: Rect) Rect {
        return area.shiftWithin(want_x - screen.x - area.x, want_y - screen.y - area.y, .{
            .x = 0,
            .y = 0,
            .width = screen.width,
            .height = screen.height,
        });
    }

    fn run(self: *Recorder, src: source.Source, settings: Settings) void {
        self.loop(src, settings) catch |err| {
            var buf: [128]u8 = undefined;
            const text = lang.print(&buf, "запись прервана: {s}", .{@errorName(err)}) catch lang.t("запись прервана");
            self.setMessage(text);
        };
        self.setState(.idle);
    }

    fn loop(self: *Recorder, src: source.Source, settings: Settings) !void {
        const path = self.path_buf[0..self.path_len];
        defer {
            if (self.view_buf) |b| self.allocator.free(b);
            self.view_buf = null;
            self.view_w = 0;
            self.view_stride = 0;
        }

        // Автопанорама — через GDI: DXGI отдаёт кадр только когда стол
        // меняется, а область едет и при неподвижном столе — кадр нужен всегда.
        // Автопанорама — только через GDI: у неё кадр нужен и на неподвижном
        // столе. В остальном путь берём из настроек записи.
        var cap = try capture.Capturer.open(self.allocator, .{
            .output = settings.monitor,
            // Автопанорама и область поперёк мониторов — через GDI.
            .backend = if (settings.follow or settings.cross_monitor) .gdi else settings.backend,
            .always_frames = settings.follow,
            .window = if (settings.backend == .wgc) switch (src) {
                .window => |h| h,
                else => null,
            } else null,
            // Окно и область снимаются с того монитора, где лежат (#121, #188):
            // без этого DXGI открывал выход 0, и область на втором мониторе
            // целиком уходила за кадр — запись выходила пустой.
            .at = sourceMonitor(src),
        });
        defer cap.deinit();
        // Область поперёк двух мониторов DXGI отдать не может: он дублирует
        // один выход и берёт кадр целиком с него, а вторая половина лежит на
        // другом. Раньше это выглядело как «в файле только первый монитор».
        // Понижаемся до GDI до того, как прочитан размер кадра: иначе он
        // остался бы размером выхода DXGI, и область обрезалась бы по нему.
        //
        // Признак тот же, что у выхода: `monitorOf` не находит монитор — значит
        // область не влезает ни в один целиком, и DXGI её не отдаст.
        if (settings.backend == .auto and !settings.follow and cap.backend() == .dxgi) {
            if (source.rectOf(src)) |a| {
                if (source.monitorOf(a) == null) cap.forceGdi() catch {};
            } else |_| {}
        }
        const screen = cap.frameSize();
        const area = try source.resolve(src, screen);

        // Звук поднимаем ДО создания файла: писатель принимает новые потоки
        // только до начала записи, и решить «пишем ли звук» задним числом
        // уже нельзя.
        var sound = audio.Feeder{
            .sources = .{
                .microphone = settings.sound,
                .system = settings.system_sound,
                .separate = settings.separate_sound,
            },
            .mic_device = settings.micDevice(),
        };
        defer sound.deinit(self.allocator);
        const origin_ns = win32.nowNs();
        if (settings.sound or settings.system_sound) sound.start(self.allocator, origin_ns);
        if (sound.failure != null or sound.system_failure != null) self.sound_failed.store(true, .monotonic);

        var enc = try encode.Writer.create(path, area.width, area.height, .{
            .fps = settings.fps,
            .preset = settings.preset,
            .bitrate_kbps = settings.bitrate_kbps,
            .gop = settings.gop,
            .audio = sound.encoderSettings(),
            .audio2 = sound.encoderSettings2(),
        });
        var finished = false;
        errdefer if (!finished) enc.abort();

        var painter = cursor.Painter.init(self.allocator, .{ .draw = settings.cursor, .clicks = settings.clicks });
        defer painter.deinit();

        // Кружок с камеры (#196). Камера поднимается до первого кадра:
        // если её нет или она занята, запись всё равно начинается, а в
        // итоге будет сказано, почему кружка не было.
        var cam: ?*camera.Capture = null;
        var cam_failed: ?camera.Failure = null;
        if (settings.camera) {
            // Превью могло ещё не отпустить устройство: ждём его, но
            // недолго — камера освобождается за один кадр.
            _ = camera.waitFree(800);
            cam = camera.Capture.start(self.allocator, settings.camDevice(), .{
                .width = settings.cam_w,
                .height = settings.cam_h,
            }) catch |err| blk: {
                cam_failed = failureOf(err);
                break :blk null;
            };
            if (cam) |cp| {
                if (cp.waitReady(1500)) |why| {
                    cam_failed = why;
                    cp.deinit();
                    cam = null;
                }
            }
        }
        defer if (cam) |cp| cp.deinit();
        const cam_at = bubblePlacement(area, &settings);
        const cam_style = bubble.Style{
            .border = settings.cam_border,
            .mirror = settings.cam_mirror,
        };
        const out_stride = area.width * 4;
        // Свой буфер нужен и для курсора, и для кружка: кадр захвата
        // открыт только на чтение, а рисовать надо поверх.
        const canvas: ?[]u8 = if (settings.cursor or cam != null)
            try self.allocator.alloc(u8, @as(usize, out_stride) * area.height)
        else
            null;
        defer if (canvas) |b| self.allocator.free(b);

        var clock = Clock{};
        clock.start(origin_ns);
        var current = area;
        var follower = pan.Follower.init(area);
        var last_pan_ns = origin_ns;
        // Тот же темп, что и у командной строки (#104): лишние кадры не
        // кодируем. После паузы расписание начинается заново.
        const paced_inside = cap.setRate(settings.fps);
        var pacer = if (paced_inside) pace.Pacer{} else pace.Pacer.forFps(settings.fps);
        // GDI снимает только область (#30); просим до `next`: кадр живёт в
        // поверхности GDI, пересоздавать её под живым кадром нельзя.
        var focused = false;

        // Слой событий (#89) — рядом с записью; см. `record` в main.zig.
        var layer_threaded: std.Io.Threaded = .init(self.allocator, .{});
        defer layer_threaded.deinit();
        const io = layer_threaded.io();
        var layer_path_buf: [1024]u8 = undefined;
        const layer_path = events.sidecarPath(&layer_path_buf, path);
        var layer_buf: [1 << 14]u8 = undefined;
        var layer_file = std.Io.Dir.cwd().createFile(io, layer_path, .{}) catch null;
        defer if (layer_file) |*f| f.close(io);
        var layer_fw = if (layer_file) |*f| f.writer(io, &layer_buf) else null;
        var layer = if (layer_fw) |*fw| (events.Writer.init(&fw.interface) catch null) else null;
        defer if (layer_fw) |*fw| fw.interface.flush() catch {};
        var tap = event_tap.Tap{};
        var last_frame_time: u64 = 0;
        // Когда последний раз писали кадр на неподвижном экране.
        var last_static_ns: u64 = 0;

        self.backend_raw.store(@intFromEnum(cap.backend()), .monotonic);
        self.area_w.store(area.width, .monotonic);
        self.area_h.store(area.height, .monotonic);

        while (!self.want_stop.load(.acquire)) {
            const now = win32.nowNs();
            const want_pause = self.want_pause.load(.acquire);
            if (want_pause != clock.isPaused()) {
                if (want_pause) {
                    clock.pause(now);
                    // Пойманное до паузы — в файл: оно относится к записи (#98).
                    try sound.drain(&enc);
                } else {
                    clock.@"resume"(now);
                    // Правке дрейфа — длину пауз: часы устройства на паузе шли (#98).
                    sound.discard();
                    sound.paused_ns = clock.paused_total_ns;
                    // Кадр, снятый до паузы, после неё уже не годится (#95).
                    cap.flush();
                    pacer.restart();
                }
                self.setState(if (want_pause) .paused else .recording);
            }
            if (clock.isPaused()) {
                // Захват звука на паузе идёт; пойманное за неё в файл идти не
                // должно, иначе звук после паузы отстаёт на всю её длину (#98).
                sound.discard();
                win32.c.Sleep(30);
                continue;
            }

            // Надпись, о которой попросили, ложится в слой и без кадра (#107).
            if (layer) |*ev| {
                painter.poll(now);
                const at = clock.elapsed(now);
                const cursor_at: ?events.Point = if (painter.position()) |p| .{ .x = p.x, .y = p.y } else null;
                self.putNotes(ev, at, cursor_at, screen.x + current.x, screen.y + current.y, current.width, current.height);
            }

            focused = cap.focus(current);
            const frame = (try cap.next(100)) orelse {
                // Экран неподвижен, а звук идёт: пока он сливался только вместе
                // с кадром, очередь (4 с) переполнялась, и рассказ поверх
                // неподвижного слайда терялся (#98).
                try sound.drain(&enc);
                self.publishSound(&sound);
                self.elapsed_ns.store(clock.elapsed(win32.nowNs()), .monotonic);
                if (cam_failed == null) {
                    if (cam) |cp| {
                        if (canvas) |buf| {
                            // Кружок живёт и на неподвижном экране: без этого
                            // лицо замирало бы до первого движения мыши.
                            // Десяти кадров в секунду хватает, чтобы оно
                            // двигалось, и это втрое дешевле полного темпа.
                            const now_ns = clock.frameTime(win32.nowNs());
                            if (now_ns -| last_static_ns >= 100 * std.time.ns_per_ms) {
                                if (cp.begin()) |f| {
                                    defer cp.unlock();
                                    bubble.draw(buf, out_stride, area.width, area.height, f.pixels, f.width, f.height, f.stride, cam_at, cam_style);
                                    // Снимок для окна-кружка делаем и здесь: на
                                    // неподвижном экране кадры идут только отсюда,
                                    // и без этого лицо на экране замирало.
                                    const now_view = win32.nowNs();
                                    if (now_view -| self.view_last_ns >= 50 * std.time.ns_per_ms) {
                                        self.view_last_ns = now_view;
                                        self.storeSelfView(f);
                                    }
                                }
                                try enc.writeFrame(buf, out_stride, now_ns);
                                last_static_ns = now_ns;
                                last_frame_time = now_ns;
                                _ = self.frames.fetchAdd(1, .monotonic);
                            }
                        }
                    }
                }
                continue;
            };

            if (src.isWindow()) {
                if (source.resolve(src, screen)) |now_area| {
                    if (now_area.x != current.x or now_area.y != current.y) {
                        current.x = now_area.x;
                        current.y = now_area.y;
                        current = current.clampTo(screen.width, screen.height);
                        current.width = area.width;
                        current.height = area.height;
                    }
                } else |_| {}
            }
            if (layer) |*ev| {
                const cursor_at: ?events.Point = if (painter.position()) |p| .{ .x = p.x, .y = p.y } else null;
                // Шаблон по горячей клавише: надпись там, где курсор,
                // в тысячных долях области, на три секунды.
                self.putNotes(
                    ev,
                    clock.frameTime(frame.timestamp_ns),
                    cursor_at,
                    screen.x + current.x,
                    screen.y + current.y,
                    current.width,
                    current.height,
                );
                tap.sampleNow(ev, clock.frameTime(frame.timestamp_ns), cursor_at, .{
                    .x = screen.x + current.x,
                    .y = screen.y + current.y,
                    .width = current.width,
                    .height = current.height,
                }) catch {
                    layer = null;
                };
            }

            // Автопанорама (#29): область записи едет за курсором.
            if (settings.follow and src == .area) {
                if (painter.position()) |pos| {
                    const pan_now = win32.nowNs();
                    current = follower.update(pos.x, pos.y, area.width, area.height, screen.width, screen.height, pan_now -| last_pan_ns);
                    last_pan_ns = pan_now;
                }
            }

            // Перенос области мышью за красные углы (#195): он важнее автопанорамы.
            // Флаг снимает поток, а не окно: иначе один и тот же сдвиг пришлось
            // бы применять на каждом кадре, и область застыла бы на месте,
            // пока не отпустят угол.
            if (src == .area and self.area_move.swap(false, .acquire)) {
                current = areaAt(
                    self.want_area_x.load(.monotonic),
                    self.want_area_y.load(.monotonic),
                    area,
                    screen,
                );
                // Область теперь рукой человека, а не за курсором: панорама
                // продолжила бы тянуть её назад, к курсору.
                follower = pan.Follower.init(current);
                last_pan_ns = win32.nowNs();
            }

            self.area_x.store(current.x, .monotonic);
            self.area_y.store(current.y, .monotonic);

            // Лишний по темпу кадр отпускаем сразу (#104).
            if (!pacer.accept(frame.timestamp_ns)) {
                cap.release();
                continue;
            }

            // GDI снял только область (#30) — кадр с нуля; DXGI — режем стол.
            const view = capture_types.cropView(frame.pixels, frame.stride, if (focused) current.atOrigin() else current);
            var pixels = view;
            var pixels_stride = frame.stride;
            if (canvas) |buf| {
                var row: u32 = 0;
                while (row < area.height) : (row += 1) {
                    const from = @as(usize, row) * frame.stride;
                    if (from + out_stride > view.len) break;
                    @memcpy(buf[@as(usize, row) * out_stride ..][0..out_stride], view[from..][0..out_stride]);
                }
                painter.poll(frame.timestamp_ns);
                painter.paint(
                    buf,
                    out_stride,
                    .{ .width = area.width, .height = area.height },
                    screen.x + current.x,
                    screen.y + current.y,
                    frame.timestamp_ns,
                );
                // Кружок поверх курсора: если мышь забрела в угол, она не
                // должна просвечивать сквозь лицо.
                if (cam_failed == null) {
                    if (cam) |cp| {
                        if (cp.begin()) |f| {
                            defer cp.unlock();
                            bubble.draw(buf, out_stride, area.width, area.height, f.pixels, f.width, f.height, f.stride, cam_at, cam_style);
                            // Кадр для окна-кружка на экране: восемь раз в
                            // секунду довольно, копия стоит доли миллисекунды.
                            const now_view = win32.nowNs();
                            if (now_view -| self.view_last_ns >= 50 * std.time.ns_per_ms) {
                                self.view_last_ns = now_view;
                                self.storeSelfView(f);
                            }
                        }
                    }
                }
                pixels = buf;
                pixels_stride = out_stride;
            }

            const frame_time = clock.frameTime(frame.timestamp_ns);
            if (frame_time < last_frame_time) _ = self.time_went_back.fetchAdd(1, .monotonic);
            last_frame_time = frame_time;
            try enc.writeFrame(pixels, pixels_stride, frame_time);
            cap.release();

            try sound.drain(&enc);
            self.publishSound(&sound);

            _ = self.frames.fetchAdd(1, .monotonic);
            self.elapsed_ns.store(clock.elapsed(win32.nowNs()), .monotonic);
            self.dropped.store(cap.stats().dropped, .monotonic);
        }

        self.setState(.stopping);
        // Крючок стенда (#102): закрытие файла нарочно долгое, чтобы проверить,
        // что окно в это время живо. Только в сборке со стендами.
        if (build_options.benches) slowFinishForBench();

        // Хвост звука: между последним кадром и остановкой ещё лежат отсчёты,
        // и без этого запись кончалась бы тишиной длиной в кадр.
        try sound.finish(&enc);
        self.publishSound(&sound);

        // Последний кадр — до остановки по часам записи (#133).
        const summary = try enc.finishAt(clock.frameTime(win32.nowNs()));
        finished = true;
        // moov в начало: своя перекладка файла, ей нужен интерфейс ввода-вывода.
        var threaded: std.Io.Threaded = .init(self.allocator, .{});
        defer threaded.deinit();
        _ = mp4.makeFastStart(threaded.io(), self.allocator, path) catch false;

        var sound_buf: [128]u8 = undefined;
        const sound_text: []const u8 = if (sound.failure) |err|
            lang.print(&sound_buf, ", БЕЗ ЗВУКА: {s}", .{errors.short(err)}) catch lang.t(", без звука")
        else if (sound.active())
            lang.print(&sound_buf, ", звук {d:.1} с", .{sound.seconds()}) catch lang.t(", со звуком")
        else
            "";

        var buf: [256]u8 = undefined;
        const cam_suffix: []const u8 = if (settings.camera)
            (if (cam_failed) |why| switch (why) {
                .startup => lang.t(", БЕЗ КАМЕРЫ: Media Foundation не поднялся"),
                .not_found => lang.t(", БЕЗ КАМЕРЫ: камера не найдена"),
                .open => lang.t(", БЕЗ КАМЕРЫ: камера занята или не открылась"),
                .format => lang.t(", БЕЗ КАМЕРЫ: камера не отдала кадров"),
                .lost => lang.t(", камера пропала посреди записи"),
            } else lang.t(", с камерой"))
        else
            "";
        const text = lang.print(&buf, "готово: {d} кадров, {d:.1} с{s}{s}, файл {s}", .{
            summary.frames,
            @as(f64, @floatFromInt(summary.duration_ns)) / @as(f64, std.time.ns_per_s),
            sound_text,
            cam_suffix,
            std.fs.path.basename(path),
        }) catch lang.t("готово");
        self.setMessage(text);
    }
};

/// Где встанет кружок в кадре записи (#196).
///
/// Место хранится долей от области (тысячные), а не точками на столе:
/// тогда «поставил здесь» одинаково верно и для всего экрана, и для
/// маленькой области, и для окна, которое двигают. Долю переводим в
/// координаты кадра и прижимаем к краю, если круг не влезает целиком.
fn bubblePlacement(area: Rect, settings: *const Settings) bubble.Placement {
    const d = bubble.diameterFor(area.width, area.height, settings.cam_size);
    if (settings.cam_fx < 0 or settings.cam_fy < 0) {
        return bubble.layout(area.width, area.height, settings.cam_size, settings.cam_margin, settings.cam_corner);
    }
    const max_x = @max(@as(i32, @intCast(area.width)) - @as(i32, @intCast(d)), 0);
    const max_y = @max(@as(i32, @intCast(area.height)) - @as(i32, @intCast(d)), 0);
    return .{
        .x = std.math.clamp(@divTrunc(settings.cam_fx * @as(i32, @intCast(area.width)), 1000), 0, max_x),
        .y = std.math.clamp(@divTrunc(settings.cam_fy * @as(i32, @intCast(area.height)), 1000), 0, max_y),
        .diameter = d,
    };
}

fn failureOf(err: anyerror) camera.Failure {
    return switch (err) {
        camera.Error.StartupFailed => .startup,
        camera.Error.NotFound => .not_found,
        camera.Error.FormatRejected => .format,
        camera.Error.Lost => .lost,
        else => .open,
    };
}

/// `ZIGREC_SLOW_FINISH_MS=1500` в окружении — и закрытие файла длится
/// полторы секунды дольше. Стенд `stop-smoke` под этим стучит в окно.
fn slowFinishForBench() void {
    var wide_buf: [32]u16 = undefined;
    const n = win32.c.GetEnvironmentVariableW(std.unicode.utf8ToUtf16LeStringLiteral("ZIGREC_SLOW_FINISH_MS"), &wide_buf, wide_buf.len);
    if (n == 0 or n >= wide_buf.len) return;
    var buf: [32]u8 = undefined;
    const len = std.unicode.utf16LeToUtf8(&buf, wide_buf[0..n]) catch return;
    const ms = std.fmt.parseInt(u32, buf[0..len], 10) catch return;
    win32.c.Sleep(@min(ms, 60_000));
}

// ---------------------------------------------------------------- тесты

test "часы: без пауз время идёт как есть" {
    var clk = Clock{};
    clk.start(1000);
    try std.testing.expectEqual(@as(u64, 500), clk.frameTime(1500));
}

test "часы: пауза вычитается из времени кадров" {
    var clk = Clock{};
    clk.start(0);
    clk.pause(1000);
    clk.@"resume"(3000); // простояли 2000
    try std.testing.expectEqual(@as(u64, 2000), clk.frameTime(4000));
}

test "часы: во время паузы таймер стоит" {
    var clk = Clock{};
    clk.start(0);
    clk.pause(1000);
    try std.testing.expect(clk.isPaused());
    try std.testing.expectEqual(@as(u64, 1000), clk.elapsed(5000));
    clk.@"resume"(5000);
    try std.testing.expect(!clk.isPaused());
    try std.testing.expectEqual(@as(u64, 1000), clk.elapsed(5000));
}

test "часы: несколько пауз складываются" {
    var clk = Clock{};
    clk.start(0);
    clk.pause(100);
    clk.@"resume"(200);
    clk.pause(300);
    clk.@"resume"(500);
    // Простояли 100 + 200 = 300.
    try std.testing.expectEqual(@as(u64, 700), clk.frameTime(1000));
}

test "часы: повторная пауза не сдвигает точку" {
    var clk = Clock{};
    clk.start(0);
    clk.pause(100);
    clk.pause(200);
    clk.@"resume"(300);
    try std.testing.expectEqual(@as(u64, 200), clk.paused_total_ns);
}

test "имя файла по шаблону" {
    var buf: [128]u8 = undefined;
    const stamp = DateTime{ .year = 2026, .month = 9, .day = 10, .hour = 3, .minute = 7, .second = 5 };
    try std.testing.expectEqualStrings(
        "zigrec-2026-09-10-03-07-05.mp4",
        try buildName(&buf, "zigrec-%d-%t.mp4", stamp, 1),
    );
    try std.testing.expectEqualStrings(
        "снимок-007.mp4",
        try buildName(&buf, "снимок-%n.mp4", stamp, 7),
    );
    try std.testing.expectEqualStrings("100%.mp4", try buildName(&buf, "100%%.mp4", stamp, 1));
    try std.testing.expectEqualStrings("%z.mp4", try buildName(&buf, "%z.mp4", stamp, 1));
}

test "состояния подписаны по-русски" {
    try std.testing.expectEqualStrings("идёт запись", State.recording.label());
    try std.testing.expectEqualStrings("пауза", State.paused.label());
}

test "центр источника: монитору точка не нужна, область идёт на свой экран" {
    // Монитор назван номером — точку не считаем.
    try std.testing.expectEqual(@as(?capture.Point, null), Recorder.sourceMonitor(.{ .monitor = 1 }));
    // Область на правом мониторе: центр 3000+200=3200 — справа от стыка 2560.
    try std.testing.expectEqual(
        @as(?capture.Point, .{ .x = 3200, .y = 350 }),
        Recorder.sourceMonitor(.{ .area = .{ .x = 3000, .y = 200, .width = 400, .height = 300 } }),
    );
}

test "перенос области: стол переводится в координаты кадра" {
    // Второй монитор справа: кадр начинается в (1920,0), шириной 1920.
    const screen = Rect{ .x = 1920, .y = 0, .width = 1920, .height = 1080 };
    // Область (в координатах кадра) в углу кадра.
    const area = Rect{ .x = 100, .y = 50, .width = 400, .height = 300 };
    // Просят поставить область в точку стола (2200,200): местная — (280,200).
    const got = Recorder.areaAt(2200, 200, area, screen);
    try std.testing.expectEqual(@as(i32, 280), got.x);
    try std.testing.expectEqual(@as(i32, 200), got.y);
    try std.testing.expectEqual(@as(u32, 400), got.width);
    try std.testing.expectEqual(@as(u32, 300), got.height);

    // За край кадра не выпускаем: место упирается в него, а размер цел.
    const edge = Recorder.areaAt(99999, 99999, area, screen);
    try std.testing.expectEqual(@as(i32, 1520), edge.x);
    try std.testing.expectEqual(@as(i32, 780), edge.y);
    try std.testing.expectEqual(@as(u32, 400), edge.width);
    try std.testing.expectEqual(@as(u32, 300), edge.height);

    // Первый монитор: начало кадра в (0,0), стол и кадр совпадают.
    const zero = Rect{ .x = 0, .y = 0, .width = 1920, .height = 1080 };
    const plain = Recorder.areaAt(500, 400, area, zero);
    try std.testing.expectEqual(@as(i32, 500), plain.x);
    try std.testing.expectEqual(@as(i32, 400), plain.y);
}

test "подписи состояния переводятся вместе с языком окон" {
    // Русская подпись — ключ и значение по умолчанию; английская берётся
    // из таблицы (#100).
    try std.testing.expectEqualStrings("готов", State.idle.label());
    lang.set(.en);
    defer lang.set(.ru);
    try std.testing.expectEqualStrings("ready", State.idle.label());
    try std.testing.expectEqualStrings("recording", State.recording.label());
}

test "кружок, поставленный мышью, переводится в координаты кадра" {
    var s = Settings{};
    s.cam_fx = 625;
    s.cam_fy = 556;
    s.cam_size = 22;
    const area = Rect{ .x = 100, .y = 100, .width = 1280, .height = 720 };
    const at = bubblePlacement(area, &s);
    try std.testing.expectEqual(@as(i32, 800), at.x);
    try std.testing.expectEqual(@as(i32, 400), at.y);
    try std.testing.expectEqual(@as(u32, 158), at.diameter);

    // Доля за краем — прижимается к краю, но не пропадает.
    s.cam_fx = 2000;
    s.cam_fy = 2000;
    const far = bubblePlacement(area, &s);
    try std.testing.expectEqual(@as(i32, 1280) - @as(i32, @intCast(far.diameter)), far.x);
    try std.testing.expectEqual(@as(i32, 720) - @as(i32, @intCast(far.diameter)), far.y);
}

test "сдвиг области просят у записи, а без неё он не проходит" {
    var rec = Recorder.init(std.testing.allocator);
    // Записи нет — просить не у кого.
    try std.testing.expect(!rec.requestAreaMove(100, 200));

    // Запись «идёт» с областью 400x300: сдвиг принимается и ложится в поля.
    rec.setState(.recording);
    rec.area_w.store(400, .monotonic);
    rec.area_h.store(300, .monotonic);
    try std.testing.expect(rec.requestAreaMove(1234, 567));
    try std.testing.expect(rec.area_move.load(.acquire));
    try std.testing.expectEqual(@as(i32, 1234), rec.want_area_x.load(.monotonic));
    try std.testing.expectEqual(@as(i32, 567), rec.want_area_y.load(.monotonic));

    // Поток снял флаг — повторно тот же сдвиг применяться не будет.
    try std.testing.expect(rec.area_move.swap(false, .acquire));
    try std.testing.expect(!rec.area_move.load(.acquire));

    // Пишем весь экран (размер нулевой) — сдвигать нечего.
    var whole = Recorder.init(std.testing.allocator);
    whole.setState(.recording);
    try std.testing.expect(!whole.requestAreaMove(10, 10));
}
