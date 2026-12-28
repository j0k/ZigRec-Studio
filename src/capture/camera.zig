//! Веб-камера: какие есть, чем снимать и как отдать кадр записи.
//!
//! Задача #196. Экран снимает `capture.zig`, звук — `sound/`, а лицо
//! в кружке — отсюда. Камера живёт в своём потоке: `ReadSample` ждёт
//! кадр у устройства, и делать это в потоке записи нельзя — экран бы
//! замирал на каждой задержке камеры. Поток записи забирает последний
//! готовый кадр под коротким замком и рисует его кругом (`bubble.zig`).
//!
//! Устройства перечисляются через Media Foundation, как микрофоны через
//! MMDevice: имя — то же, что в «Параметрах» Windows, а номер — symbolic
//! link, он не меняется, пока камеру не переставят в другой порт.
//!
//! Камера — не экран: её могут выдернуть, занять другой программой или
//! запретить политикой. Поэтому здесь нет «обязательно получится»: не
//! вышло — запись идёт без кружка, а человек узнаёт об этом словами,
//! а не по пустому углу в готовом файле.
const std = @import("std");
const builtin = @import("builtin");
const win32 = @import("../win32.zig");
const c = win32.c;

/// Больше камер на машине не бывает в разумной жизни.
pub const max_devices = 16;
/// Symbolic link камеры — строка длинная: `\\?\usb#vid_...#{65e8773d-...}\global`.
pub const max_id = 512;
/// Имя устройства: «Web-camera Oracle PRO».
pub const max_name = 128;

/// Сколько точек просим у камеры по ширине. Больше не нужно: круг на
/// экране 1080p — 237 точек, и полутысячи хватает с запасом даже на 4K.
/// Меньше — лицо начнёт мылиться при увеличении.
pub const want_width: u32 = 480;

pub const default_label = "по умолчанию (как в Windows)";
pub const missing_label = "запомненная камера не найдена — берётся та, что по умолчанию";

pub const Device = struct {
    id: [max_id]u8 = @splat(0),
    id_len: usize = 0,
    name: [max_name]u8 = @splat(0),
    name_len: usize = 0,

    pub fn deviceId(self: *const Device) []const u8 {
        return self.id[0..self.id_len];
    }

    pub fn deviceName(self: *const Device) []const u8 {
        return self.name[0..self.name_len];
    }

    /// Собрать запись руками: для тестов и стендов.
    pub fn make(id: []const u8, name: []const u8) Device {
        var d = Device{};
        d.id_len = @min(id.len, d.id.len);
        @memcpy(d.id[0..d.id_len], id[0..d.id_len]);
        d.name_len = @min(name.len, d.name.len);
        @memcpy(d.name[0..d.name_len], name[0..d.name_len]);
        return d;
    }
};

/// Где в списке камера с таким номером. Пустой номер — «по умолчанию».
pub fn indexOf(found: []const Device, id: []const u8) ?usize {
    if (id.len == 0) return null;
    for (found, 0..) |*d, i| {
        if (std.mem.eql(u8, d.deviceId(), id)) return i;
    }
    return null;
}

/// Как назвать выбранное: имя устройства, «по умолчанию» или честное
/// «не найдена».
pub fn nameFor(found: []const Device, id: []const u8) []const u8 {
    if (id.len == 0) return default_label;
    if (indexOf(found, id)) |i| return found[i].deviceName();
    return missing_label;
}

fn releaseCom(p: anytype) void {
    _ = p.*.lpVtbl.*.Release.?(p);
}

/// `MFEnumDeviceSources`.
///
/// Функция объявлена в `mfidl.h`, но её нет ни в mingw-овском `mfplat.def`,
/// ни в самой `mfplat.dll`: на этой Windows она живёт в `mf.dll`. Поэтому
/// адрес берётся у библиотеки при запуске: сначала у `mfplat`, потом у `mf`;
/// в Windows без медиа-компонентов не найдётся ни там, ни там — и это
/// честный отказ, а не падение при запуске.
fn enumDeviceSources(attrs: ?*c.IMFAttributes, acts: *[*c][*c]c.IMFActivate, count: *c.UINT) bool {
    const call = mfProc("MFEnumDeviceSources") orelse return false;
    return !win32.failed(call(attrs, acts, count));
}

/// Адрес функции Media Foundation по имени, из той библиотеки, где она есть.
fn mfProc(comptime name: [:0]const u8) ?*const @TypeOf(@field(c, name)) {
    const dlls = [_][]const u8{ "mfplat.dll", "mf.dll" };
    for (dlls) |dll| {
        var buf: [32]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&buf, dll) catch return null;
        buf[n] = 0;
        const lib = c.LoadLibraryW(@ptrCast(&buf)) orelse continue;
        defer _ = c.FreeLibrary(lib);
        const proc = c.GetProcAddress(lib, name) orelse continue;
        return @ptrCast(proc);
    }
    return null;
}

/// Имя и номер устройства из `IMFActivate`.
fn readActivate(activate: anytype) ?Device {
    var d = Device{};

    var name_w: ?[*:0]u16 = null;
    var name_len: c.UINT = 0;
    if (win32.failed(activate.*.lpVtbl.*.GetAllocatedString.?(
        activate,
        &c.MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME,
        @ptrCast(&name_w),
        &name_len,
    ))) return null;
    defer c.CoTaskMemFree(@ptrCast(name_w));
    if (name_w) |text| {
        var buf: [max_name]u8 = undefined;
        const len = std.unicode.utf16LeToUtf8(&buf, std.mem.span(text)) catch 0;
        d.name_len = @min(len, d.name.len);
        @memcpy(d.name[0..d.name_len], buf[0..d.name_len]);
    }

    var id_w: ?[*:0]u16 = null;
    var id_len: c.UINT = 0;
    if (win32.failed(activate.*.lpVtbl.*.GetAllocatedString.?(
        activate,
        &c.MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_SYMBOLIC_LINK,
        @ptrCast(&id_w),
        &id_len,
    ))) return null;
    defer c.CoTaskMemFree(@ptrCast(id_w));
    if (id_w) |text| {
        var buf: [max_id]u8 = undefined;
        const len = std.unicode.utf16LeToUtf8(&buf, std.mem.span(text)) catch 0;
        d.id_len = @min(len, d.id.len);
        @memcpy(d.id[0..d.id_len], buf[0..d.id_len]);
    }
    if (d.id_len == 0) return null;
    if (d.name_len == 0) {
        // Имени нет — покажем хотя бы номер, иначе строка списка пустая.
        d.name_len = @min(d.id_len, d.name.len);
        @memcpy(d.name[0..d.name_len], d.id[0..d.name_len]);
    }
    return d;
}

/// Спросить у Windows камеры, которые сейчас включены.
pub fn list(out: *[max_devices]Device) []Device {
    if (builtin.os.tag != .windows) return out[0..0];

    _ = c.CoInitializeEx(null, c.COINIT_MULTITHREADED);
    defer c.CoUninitialize();
    if (win32.failed(c.MFStartup(c.MF_VERSION, c.MFSTARTUP_LITE))) return out[0..0];
    defer _ = c.MFShutdown();

    var attrs: ?*c.IMFAttributes = null;
    if (win32.failed(c.MFCreateAttributes(&attrs, 1))) return out[0..0];
    defer releaseCom(attrs.?);
    _ = attrs.?.lpVtbl.*.SetGUID.?(
        attrs.?,
        &c.MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
        &c.MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID,
    );

    var acts: [*c][*c]c.IMFActivate = null;
    var count: c.UINT = 0;
    if (!enumDeviceSources(attrs, &acts, &count)) return out[0..0];
    defer {
        var i: usize = 0;
        while (i < count) : (i += 1) releaseCom(acts[i]);
        c.CoTaskMemFree(@ptrCast(acts));
    }

    var n: usize = 0;
    var i: usize = 0;
    while (i < count and n < out.len) : (i += 1) {
        if (readActivate(acts[i])) |d| {
            out[n] = d;
            n += 1;
        }
    }
    return out[0..n];
}

/// Разрешение, которое камера умеет отдавать. Список — из её собственных
/// типов (`GetNativeMediaType`), а не из догадок: у каждой камеры он свой.
pub const max_modes = 16;

pub const Mode = struct {
    width: u32,
    height: u32,

    pub fn sameAs(self: Mode, other: Mode) bool {
        return self.width == other.width and self.height == other.height;
    }
};

/// Подходит ли устройство под просьбу: номер, имя или «любая».
fn matches(activate: anytype, wanted: []const u8) bool {
    if (wanted.len == 0) return true;
    const made = readActivate(activate) orelse return false;
    return std.mem.eql(u8, made.deviceId(), wanted) or std.mem.eql(u8, made.deviceName(), wanted);
}

/// Какие разрешения отдаёт камера — её собственные типы, без догадок.
///
/// Виртуальные драйверы (RealSense) в списке камер есть, а типов не дают;
/// тогда список пуст, и окно честно показывает только «авто».
pub fn modesOf(device_id: []const u8, out: *[max_modes]Mode) []Mode {
    if (builtin.os.tag != .windows) return out[0..0];

    _ = c.CoInitializeEx(null, c.COINIT_MULTITHREADED);
    defer c.CoUninitialize();
    if (win32.failed(c.MFStartup(c.MF_VERSION, c.MFSTARTUP_LITE))) return out[0..0];
    defer _ = c.MFShutdown();

    var attrs: ?*c.IMFAttributes = null;
    if (win32.failed(c.MFCreateAttributes(&attrs, 1))) return out[0..0];
    defer releaseCom(attrs.?);
    _ = attrs.?.lpVtbl.*.SetGUID.?(
        attrs.?,
        &c.MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
        &c.MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID,
    );

    var acts: [*c][*c]c.IMFActivate = null;
    var count: c.UINT = 0;
    if (!enumDeviceSources(attrs, &acts, &count)) return out[0..0];
    defer {
        var i: usize = 0;
        while (i < count) : (i += 1) releaseCom(acts[i]);
        c.CoTaskMemFree(@ptrCast(acts));
    }

    var chosen: ?[*c]c.IMFActivate = null;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        if (matches(acts[i], device_id)) {
            chosen = acts[i];
            break;
        }
    }
    const activate = chosen orelse return out[0..0];

    var source: ?*c.IMFMediaSource = null;
    if (win32.failed(activate.*.lpVtbl.*.ActivateObject.?(
        activate,
        &c.IID_IMFMediaSource,
        @ptrCast(&source),
    ))) return out[0..0];
    defer releaseCom(source.?);

    var reader: ?*c.IMFSourceReader = null;
    if (win32.failed(c.MFCreateSourceReaderFromMediaSource(source, null, &reader)))
        return out[0..0];
    defer releaseCom(reader.?);

    var n: usize = 0;
    var index: u32 = 0;
    while (index < 64 and n < out.len) : (index += 1) {
        var mt: ?*c.IMFMediaType = null;
        if (win32.failed(reader.?.lpVtbl.*.GetNativeMediaType.?(
            reader.?,
            c.MF_SOURCE_READER_FIRST_VIDEO_STREAM,
            index,
            &mt,
        ))) break;
        defer releaseCom(mt.?);

        var size: u64 = 0;
        _ = mt.?.lpVtbl.*.GetUINT64.?(mt.?, &c.MF_MT_FRAME_SIZE, &size);
        const w: u32 = @intCast(size >> 32);
        const h: u32 = @intCast(size & 0xFFFF_FFFF);
        if (w == 0 or h == 0) continue;

        const mode = Mode{ .width = w, .height = h };
        var known = false;
        for (out[0..n]) |have| {
            if (have.sameAs(mode)) {
                known = true;
                break;
            }
        }
        if (!known) {
            out[n] = mode;
            n += 1;
        }
    }

    // Мелкие — первыми: человек ищет свой размер там же, где остальные
    // программы его показывают.
    std.mem.sort(Mode, out[0..n], {}, struct {
        fn less(_: void, a: Mode, b: Mode) bool {
            return @as(u64, a.width) * a.height < @as(u64, b.width) * b.height;
        }
    }.less);
    return out[0..n];
}

/// Сколько камер сейчас открыто в процессе. Запись спрашивает: превью
/// могло ещё не отпустить устройство, и открывать его вторым значит
/// получить отказ «занято».
var open_devices: std.atomic.Value(u32) = .init(0);

pub fn busy() bool {
    return open_devices.load(.acquire) != 0;
}

/// Подождать, пока прежний владелец отпустит камеру. Ждём мало и только
/// при запуске записи: это единицы миллисекунд, а не работа окна.
pub fn waitFree(timeout_ms: u32) bool {
    var waited: u32 = 0;
    while (busy()) {
        if (waited >= timeout_ms) return false;
        c.Sleep(10);
        waited += 10;
    }
    return true;
}

/// Что пошло не так с камерой. Перечисление, а не текст: слова выбирает
/// тот, кто показывает, — окно или командная строка.
pub const Error = error{
    /// Media Foundation не поднялся: старая Windows или сломанные службы.
    StartupFailed,
    /// Ни одной камеры, а «по умолчанию» брать нечего.
    NotFound,
    /// Камера есть, но не открылась: занята другой программой или её
    /// не пускает политика.
    OpenFailed,
    /// Устройство не отдало ни одного размера в RGB32 — снимать нечем.
    FormatRejected,
    /// Камера отказала посреди потока: выдернули шнур или её отобрали.
    Lost,
    OutOfMemory,
};

pub const Failure = enum {
    startup,
    not_found,
    open,
    format,
    /// Камера исчезла посреди записи: выдернули шнур или она уснула.
    lost,

    pub fn err(self: Failure) Error {
        return switch (self) {
            .startup => Error.StartupFailed,
            .not_found => Error.NotFound,
            .open => Error.OpenFailed,
            .format => Error.FormatRejected,
            .lost => Error.OpenFailed,
        };
    }
};

/// Кадр камеры, каким его видит поток записи. Живёт под замком: пока
/// вызывающий рисует круг, камера пишет в другой буфер.
pub const Frame = struct {
    pixels: []const u8,
    width: u32,
    height: u32,
    stride: usize,
    /// Номер кадра. По нему видно, пришёл ли новый: на неподвижном лице
    /// камера всё равно отдаёт кадры, но повторять их незачем.
    seq: u64,
};

pub const Capture = struct {
    allocator: std.mem.Allocator,
    device_id: [max_id]u8 = @splat(0),
    device_id_len: usize = 0,

    thread: ?std.Thread = null,
    stop: std.atomic.Value(bool) = .init(false),
    /// Первый кадр пришёл — камеру можно считать живой.
    ready: std.atomic.Value(bool) = .init(false),
    failure_raw: std.atomic.Value(u8) = .init(0),
    frames: std.atomic.Value(u64) = .init(0),

    mutex: std.Io.Mutex = .init,
    /// Своя среда ввода-вывода: замок в Zig 0.16 берёт её у `Io`, а не
    /// у потока. Нужна ровно для замка — камера ничего не читает с диска.
    threaded: std.Io.Threaded = undefined,
    io: std.Io = undefined,
    /// Два буфера по кругу: камера пишет в задний, запись читает передний.
    buffers: [2]?[]u8 = .{ null, null },
    front: usize = 0,
    frame_w: u32 = 0,
    frame_h: u32 = 0,
    frame_stride: usize = 0,
    seq: u64 = 0,

    /// Какое разрешение просили у камеры. Ноль в обоих полях — «авто»:
    /// берём не шире `want_width` и сохраняем пропорции устройства.
    want_w: u32 = 0,
    want_h: u32 = 0,

    /// Сколько владельцев у объекта: вызывающий и поток камеры.
    ///
    /// Остановка больше не ждёт поток. Раньше `deinit` делал `join`, а
    /// `ReadSample` может не вернуться вовсе — камеру забрали, шнур
    /// дёрнули, — и окно повисало на ровном месте. Теперь `deinit` только
    /// просит остановиться и отпускает свою долю; поток отпустит свою,
    /// когда закончит, и тогда всё освободится. Окно не ждёт никогда.
    refs: std.atomic.Value(u32) = .init(2),
    /// Поток закончил: камера отпущена, ждать её больше незачем.
    closed: std.atomic.Value(bool) = .init(false),

    const none: u8 = 0;

    /// Что просить у устройства. Разрешение — не украшение: камера
    /// с 1080p даёт лицо крупнее и резче, но декодировать его дороже,
    /// поэтому по умолчанию берётся разумная середина.
    pub const Options = struct {
        width: u32 = 0,
        height: u32 = 0,
    };

    pub fn deviceId(self: *const Capture) []const u8 {
        return self.device_id[0..self.device_id_len];
    }

    /// Открыть камеру и начать снимать. Открытие идёт в своём потоке:
    /// устройство отвечает не мгновенно, а окно записи не должно ждать.
    pub fn start(allocator: std.mem.Allocator, id: []const u8, opts: Options) Error!*Capture {
        if (builtin.os.tag != .windows) return Error.NotFound;
        const self = try allocator.create(Capture);
        self.* = .{ .allocator = allocator, .want_w = opts.width, .want_h = opts.height };
        self.threaded = .init(allocator, .{});
        self.io = self.threaded.io();
        self.device_id_len = @min(id.len, self.device_id.len);
        @memcpy(self.device_id[0..self.device_id_len], id[0..self.device_id_len]);
        self.thread = std.Thread.spawn(.{}, run, .{self}) catch {
            allocator.destroy(self);
            return Error.OpenFailed;
        };
        return self;
    }

    /// Попросить камеру остановиться и не ждать её. Устройство может
    /// ответить не сразу; окно в это время должно оставаться живым.
    pub fn deinit(self: *Capture) void {
        self.stop.store(true, .release);
        if (self.thread) |t| {
            t.detach();
            self.thread = null;
        }
        self.release();
    }

    fn release(self: *Capture) void {
        if (self.refs.fetchSub(1, .acq_rel) != 1) return;
        for (&self.buffers) |*buf| {
            if (buf.*) |b| self.allocator.free(b);
            buf.* = null;
        }
        self.threaded.deinit();
        self.allocator.destroy(self);
    }

    /// Дождаться первого кадра или отказа. Камера обычно отвечает за
    /// десятые доли секунды; полторы секунды — уже «не отвечает».
    pub fn waitReady(self: *Capture, timeout_ms: u32) ?Failure {
        const deadline = win32.nowNs() + @as(u64, timeout_ms) * std.time.ns_per_ms;
        while (true) {
            if (self.ready.load(.acquire)) return null;
            if (self.failure_raw.load(.acquire) != none) return self.failure();
            if (win32.nowNs() >= deadline) break;
            c.Sleep(5);
        }
        return .open;
    }

    pub fn failure(self: *const Capture) ?Failure {
        const raw = self.failure_raw.load(.acquire);
        if (raw == none) return null;
        return @enumFromInt(raw);
    }

    /// Взять передний кадр под замком. `null` — камера ещё не дала ни
    /// одного кадра. После рисования обязателен `unlock`.
    pub fn begin(self: *Capture) ?Frame {
        self.mutex.lockUncancelable(self.io);
        const buf = self.buffers[self.front] orelse {
            self.mutex.unlock(self.io);
            return null;
        };
        return .{
            .pixels = buf,
            .width = self.frame_w,
            .height = self.frame_h,
            .stride = self.frame_stride,
            .seq = self.seq,
        };
    }

    pub fn unlock(self: *Capture) void {
        self.mutex.unlock(self.io);
    }

    /// Размер кадра камеры. Читают после `waitReady`: до первого кадра
    /// он нулевой, и это честный ответ «ещё не знаю».
    pub fn frameWidth(self: *const Capture) u32 {
        return self.frame_w;
    }

    pub fn frameHeight(self: *const Capture) u32 {
        return self.frame_h;
    }

    fn fail(self: *Capture, why: Failure) void {
        self.failure_raw.store(@intFromEnum(why), .release);
    }

    fn run(self: *Capture) void {
        worker(self) catch |err| {
            self.fail(switch (err) {
                Error.StartupFailed => .startup,
                Error.NotFound => .not_found,
                Error.FormatRejected => .format,
                Error.Lost => .lost,
                error.OutOfMemory => .open,
                else => .open,
            });
        };
        self.closed.store(true, .release);
        self.release();
    }

    fn worker(self: *Capture) !void {
        _ = c.CoInitializeEx(null, c.COINIT_MULTITHREADED);
        defer c.CoUninitialize();
        if (win32.failed(c.MFStartup(c.MF_VERSION, c.MFSTARTUP_LITE))) return Error.StartupFailed;
        defer _ = c.MFShutdown();

        var attrs: ?*c.IMFAttributes = null;
        if (win32.failed(c.MFCreateAttributes(&attrs, 1))) return Error.OpenFailed;
        defer releaseCom(attrs.?);
        _ = attrs.?.lpVtbl.*.SetGUID.?(
            attrs.?,
            &c.MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
            &c.MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID,
        );

        var acts: [*c][*c]c.IMFActivate = null;
        var count: c.UINT = 0;
        if (!enumDeviceSources(attrs, &acts, &count)) return Error.NotFound;
        defer {
            var i: usize = 0;
            while (i < count) : (i += 1) releaseCom(acts[i]);
            c.CoTaskMemFree(@ptrCast(acts));
        }

        // Какая камера: названная или первая, которая действительно даёт
        // кадры. «Первая в списке» — не то же, что рабочая: виртуальные
        // драйверы (RealSense) числятся камерами, но потока не отдают,
        // поэтому камера по умолчанию перебирается до первой живой.
        const wanted = self.deviceId();
        var i: usize = 0;
        while (i < count) : (i += 1) {
            if (wanted.len != 0) {
                const made = readActivate(acts[i]) orelse continue;
                const by_id = std.mem.eql(u8, made.deviceId(), wanted);
                const by_name = std.mem.eql(u8, made.deviceName(), wanted);
                if (!by_id and !by_name) continue;
            }
            self.stream(acts[i]) catch |err| {
                // После первого кадра камера — уже часть записи: подменить
                // её другой молча значит показать не того человека.
                if (wanted.len != 0 or self.ready.load(.acquire)) return err;
                continue;
            };
            return;
        }
        return Error.NotFound;
    }

    /// Открыть камеру и отдавать её кадры, пока не попросят остановиться.
    fn stream(self: *Capture, activate: anytype) !void {
        var source: ?*c.IMFMediaSource = null;
        if (win32.failed(activate.*.lpVtbl.*.ActivateObject.?(
            activate,
            &c.IID_IMFMediaSource,
            @ptrCast(&source),
        ))) return Error.OpenFailed;
        defer releaseCom(source.?);
        // Устройство открыто, пока мы в `stream`. Запись ждёт этот счётчик,
        // прежде чем открывать камеру себе: иначе два `ActivateObject`
        // подрались бы за одно устройство.
        _ = open_devices.fetchAdd(1, .acq_rel);
        defer _ = open_devices.fetchSub(1, .acq_rel);

        // Расширенная обработка: она и переводит YUYV/MJPEG в BGRA,
        // и масштабирует до нужного размера. Без неё камера отдаст свой
        // формат, а разбирать MJPEG своими руками — отдельная программа.
        var reader_attrs: ?*c.IMFAttributes = null;
        if (win32.failed(c.MFCreateAttributes(&reader_attrs, 1))) return Error.OpenFailed;
        defer releaseCom(reader_attrs.?);
        _ = reader_attrs.?.lpVtbl.*.SetUINT32.?(
            reader_attrs.?,
            &c.MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING,
            1,
        );

        var reader: ?*c.IMFSourceReader = null;
        if (win32.failed(c.MFCreateSourceReaderFromMediaSource(source, reader_attrs, &reader)))
            return Error.OpenFailed;
        defer releaseCom(reader.?);

        const rd = reader.?;
        _ = rd.lpVtbl.*.SetStreamSelection.?(rd, c.MF_SOURCE_READER_ALL_STREAMS, 0);
        _ = rd.lpVtbl.*.SetStreamSelection.?(rd, c.MF_SOURCE_READER_FIRST_VIDEO_STREAM, 1);

        // Собственный размер камеры: по нему выбираем, до чего сжимать.
        var native: ?*c.IMFMediaType = null;
        if (win32.failed(rd.lpVtbl.*.GetNativeMediaType.?(
            rd,
            c.MF_SOURCE_READER_FIRST_VIDEO_STREAM,
            0,
            &native,
        ))) return Error.FormatRejected;
        var native_size: u64 = 0;
        _ = native.?.lpVtbl.*.GetUINT64.?(native.?, &c.MF_MT_FRAME_SIZE, &native_size);
        releaseCom(native.?);
        const native_w: u32 = @intCast(native_size >> 32);
        const native_h: u32 = @intCast(native_size & 0xFFFF_FFFF);
        if (native_w == 0 or native_h == 0) return Error.FormatRejected;

        const target_w = @min(native_w, want_width) & ~@as(u32, 1);
        var target_h = @as(u64, target_w) * native_h / native_w;
        target_h &= ~@as(u64, 1);
        if (target_h == 0) target_h = 2;

        // Просили конкретное разрешение — пробуем его, и только потом
        // откатываемся к «авто»: человек выбрал его не для красоты.
        var sized = false;
        if (self.want_w != 0 and self.want_h != 0) {
            sized = trySetSize(rd, self.want_w & ~@as(u32, 1), self.want_h & ~@as(u32, 1));
        }
        if (!sized) {
            if (!trySetSize(rd, @intCast(target_w), @intCast(target_h))) {
                // Камера не согласилась ни на выбранное, ни на сжатие —
                // берём её родной размер.
                if (!trySetSize(rd, native_w & ~@as(u32, 1), native_h & ~@as(u32, 1)))
                    return Error.FormatRejected;
            }
        }

        // Что получилось на самом деле: размер и шаг строки.
        var current: ?*c.IMFMediaType = null;
        if (win32.failed(rd.lpVtbl.*.GetCurrentMediaType.?(
            rd,
            c.MF_SOURCE_READER_FIRST_VIDEO_STREAM,
            &current,
        ))) return Error.FormatRejected;
        defer releaseCom(current.?);
        var size: u64 = 0;
        _ = current.?.lpVtbl.*.GetUINT64.?(current.?, &c.MF_MT_FRAME_SIZE, &size);
        const w: u32 = @intCast(size >> 32);
        const h: u32 = @intCast(size & 0xFFFF_FFFF);
        if (w == 0 or h == 0) return Error.FormatRejected;
        var raw_stride: u32 = w * 4;
        _ = current.?.lpVtbl.*.GetUINT32.?(current.?, &c.MF_MT_DEFAULT_STRIDE, &raw_stride);
        const stride: i32 = @bitCast(raw_stride);
        const abs_stride: usize = @intCast(if (stride < 0) -stride else stride);

        self.mutex.lockUncancelable(self.io);
        self.frame_w = w;
        self.frame_h = h;
        self.frame_stride = @as(usize, w) * 4;
        self.mutex.unlock(self.io);

        const buf_a = try self.allocator.alloc(u8, @as(usize, w) * h * 4);
        errdefer self.allocator.free(buf_a);
        const buf_b = try self.allocator.alloc(u8, @as(usize, w) * h * 4);
        errdefer self.allocator.free(buf_b);
        self.mutex.lockUncancelable(self.io);
        self.buffers = .{ buf_a, buf_b };
        self.front = 0;
        self.mutex.unlock(self.io);

        var back: usize = 1;
        while (!self.stop.load(.acquire)) {
            var flags: c.DWORD = 0;
            var sample: ?*c.IMFSample = null;
            if (win32.failed(rd.lpVtbl.*.ReadSample.?(
                rd,
                c.MF_SOURCE_READER_FIRST_VIDEO_STREAM,
                0,
                null,
                &flags,
                null,
                &sample,
            ))) return Error.Lost;
            defer if (sample) |s| releaseCom(s);
            if (flags & c.MF_SOURCE_READERF_ENDOFSTREAM != 0) return;
            if (flags & c.MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED != 0) {
                // Камера сменила формат на ходу (редко, но бывает при
                // переключении её настроек извне). Кадр этого размера
                // уже не подходит — пишем без него, пока формат не вернётся.
                continue;
            }
            const s = sample orelse continue;

            var buffer: ?*c.IMFMediaBuffer = null;
            if (win32.failed(s.lpVtbl.*.ConvertToContiguousBuffer.?(s, &buffer))) continue;
            defer releaseCom(buffer.?);

            var ptr: [*c]u8 = null;
            var max_len: c.DWORD = 0;
            var cur_len: c.DWORD = 0;
            if (win32.failed(buffer.?.lpVtbl.*.Lock.?(buffer.?, &ptr, &max_len, &cur_len))) continue;
            defer _ = buffer.?.lpVtbl.*.Unlock.?(buffer.?);
            if (cur_len < abs_stride * h) continue;

            self.mutex.lockUncancelable(self.io);
            const dest = self.buffers[back] orelse {
                self.mutex.unlock(self.io);
                continue;
            };
            var row: u32 = 0;
            while (row < h) : (row += 1) {
                const from_row = if (stride < 0) h - 1 - row else row;
                const from = @as(usize, from_row) * abs_stride;
                const to = @as(usize, row) * @as(usize, w) * 4;
                @memcpy(dest[to..][0 .. @as(usize, w) * 4], ptr[from..][0 .. @as(usize, w) * 4]);
            }
            self.front = back;
            back = 1 - back;
            self.seq += 1;
            const seq = self.seq;
            self.mutex.unlock(self.io);

            self.frames.store(seq, .monotonic);
            self.ready.store(true, .release);
        }
    }
};

fn trySetSize(rd: *c.IMFSourceReader, w: u32, h: u32) bool {
    var mt: ?*c.IMFMediaType = null;
    if (win32.failed(c.MFCreateMediaType(&mt))) return false;
    defer releaseCom(mt.?);
    const t = mt.?;
    _ = t.lpVtbl.*.SetGUID.?(t, &c.MF_MT_MAJOR_TYPE, &c.MFMediaType_Video);
    _ = t.lpVtbl.*.SetGUID.?(t, &c.MF_MT_SUBTYPE, &c.MFVideoFormat_RGB32);
    _ = t.lpVtbl.*.SetUINT32.?(t, &c.MF_MT_INTERLACE_MODE, c.MFVideoInterlace_Progressive);
    _ = t.lpVtbl.*.SetUINT64.?(t, &c.MF_MT_FRAME_SIZE, win32.pack2(w, h));
    _ = t.lpVtbl.*.SetUINT64.?(t, &c.MF_MT_PIXEL_ASPECT_RATIO, win32.pack2(1, 1));
    return !win32.failed(rd.lpVtbl.*.SetCurrentMediaType.?(
        rd,
        c.MF_SOURCE_READER_FIRST_VIDEO_STREAM,
        null,
        t,
    ));
}

test "камера опознаётся по номеру, а по имени — только для показа" {
    var list_buf: [2]Device = .{ .{}, .{} };
    list_buf[0] = Device.make("\\\\?\\usb#vid_1bcf", "Web-camera Oracle PRO");
    list_buf[1] = Device.make("\\\\?\\usb#vid_8086", "RealSense");
    const found = list_buf[0..2];

    try std.testing.expectEqual(@as(?usize, 1), indexOf(found, "\\\\?\\usb#vid_8086"));
    try std.testing.expectEqual(@as(?usize, null), indexOf(found, ""));
    try std.testing.expectEqualStrings("RealSense", nameFor(found, "\\\\?\\usb#vid_8086"));
    try std.testing.expectEqualStrings(default_label, nameFor(found, ""));
    try std.testing.expectEqualStrings(missing_label, nameFor(found, "\\\\?\\usb#vid_0000"));
}

test "имя устройства не вылезает за буфер" {
    const long = "x" ** 300;
    const d = Device.make("id", long);
    try std.testing.expectEqual(@as(usize, max_name), d.name_len);
    try std.testing.expectEqual(@as(usize, 2), d.id_len);
}
