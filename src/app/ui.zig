//! Окно записи: кнопки, индикатор, трей, горячие клавиши, выбор области рамкой.
//!
//! Задачи #18 и #19.
//!
//! **Решение по оконному стеку (задача #18).** Взяли чистый Win32 с обычными
//! системными элементами, без Direct2D и без ImGui. Причины: exe остаётся
//! маленьким и без зависимостей, элементы выглядят так же, как во всей системе,
//! и рисовать здесь нечего — это панель из шести кнопок и строки состояния.
//! Direct2D понадобится редактору, когда дойдёт дело до таймлайна; тогда его и
//! добавим рядом, а не потащим сейчас ради одной панели.
//!
//! Всё — широкие версии функций (`CreateWindowExW`, `GetWindowTextW`):
//! узкие отдают текст в кодировке системы, и русские подписи превращаются в мусор.
const std = @import("std");
const builtin = @import("builtin");
const win32 = @import("../win32.zig");
const c = win32.c;
const recorder = @import("recorder.zig");
const source = @import("../capture/source.zig");
const aspect = @import("aspect.zig");
const spectrum = @import("../sound/spectrum.zig");
const capture_types = @import("../capture/capture_types.zig");
const version = @import("../version.zig");
const errors = @import("../errors.zig");
const frame_overlay = @import("../capture/frame_overlay.zig");
const rec_dot = @import("../capture/rec_dot.zig");
const mic = @import("../sound/mic.zig");
const devices = @import("../sound/devices.zig");
const camera = @import("../capture/camera.zig");
const bubble = @import("../capture/bubble.zig");
const cam_preview = @import("../capture/cam_preview.zig");
const live_bubble = @import("../capture/live_bubble.zig");
const probe_mod = @import("../sound/probe.zig");
const play = @import("../sound/play.zig");
const sound_track = @import("../sound/track.zig");
const gain = @import("../sound/gain.zig");
const control = @import("control.zig");
const mcp = @import("mcp.zig");
const settings_mod = @import("settings.zig");
const lang = @import("../lang.zig");
const paths = @import("paths.zig");
const recent_mod = @import("recent.zig");
const capture = @import("../capture/capture.zig");
const png = @import("../file/png.zig");
const media = @import("../file/media.zig");
const mp4 = @import("../file/mp4.zig");
const prepare = @import("../edit/prepare.zig");
const export_mod = @import("../file/export.zig");
const mixdown = @import("../edit/mixdown.zig");
const zigwav = @import("../sound/wav.zig");
const project_file = @import("../file/project_file.zig");
const timeline = @import("../edit/timeline.zig");
const marks_mod = @import("../edit/marks.zig");
const events_mod = @import("../file/events.zig");
const annotations = @import("../edit/annotations.zig");
const hotkey_mod = @import("hotkey.zig");
const tray_menu = @import("tray_menu.zig");
const listen = @import("listen.zig");
const corner = @import("mcp_corner.zig");
const interfaces = @import("interfaces.zig");
const boost_mod = @import("boost.zig");
const remote = @import("remote.zig");
const remote_win = @import("remote_win.zig");

pub const Rect = capture_types.Rect;

const id_record = 101;
const id_pause = 102;
const id_area = 103;
const id_window = 114;
/// С этого номера идут строки списка окон во всплывающем меню.
const id_window_base = 900;
const id_full = 104;
const id_cursor = 105;
const id_open = 106;
/// Пункты меню формата кадра (просьба владельца 28.09.2026): первый —
/// «свободно», дальше разрешения, потом соотношения. Номер пункта прямо
/// указывает в список — иначе добавление разрешения правилось бы в двух
/// местах, и однажды они разошлись бы.
const id_fmt_free = 360;
const id_fmt_size0 = 361;
/// Пункты «для телефона»: отдельная секция после размеров экрана.
const id_fmt_mobile0 = 391;
const id_fmt_ratio0 = 371;
/// Размеры, посчитанные от самого экрана: целиком, половина, четверть.
const id_fmt_screen0 = 381;
/// Строка соотношений: один пункт меню на все четыре.
const id_fmt_ratio_row = 390;
/// Метка данных строки: по ней обработчик рисования узнаёт свой пункт.
const ratio_row_mark: usize = 0xF0A0;

/// Ширина поля со стрелкой внутри кнопки «Записать область».
const drop_w: i32 = 26;

/// Кнопка «открыть папку записей» (просьба владельца 28.09.2026).
///
/// Номер открыт наружу ради стенда: тот спрашивает окно, есть ли такая
/// кнопка и доступна ли она. Иначе «кнопка добавлена» проверялось бы
/// глазами, а глаза в check.cmd не встроишь.
pub const id_open_dir = 352;
const id_fps = 107;
const id_preset = 108;
/// Кнопка «Записать область». Номер открыт ради стенда menu-shot: он
/// открывает меню формата тем же путём, что и человек.
pub const id_area_rec = 109;
/// Галочка «Звук». Открыта наружу ради стенда `readme-shot`: он включает
/// звук тем же путём, что и человек, — щелчком по этой галочке.
pub const id_sound = 110;
/// Галочка «Системный звук»: то, что идёт в колонки.
const id_system_sound = 116;
/// Галочка «врозь»: микрофон и колонки двумя дорожками.
const id_separate = 117;
const id_server = 111;
const id_editor = 112;
const id_server_help = 113;
/// Надпись с адресом в уголке: по ней щёлкают, чтобы попасть в настройки.
const id_server_addr = 115;
/// «Редактировать»: последняя запись — сразу в редактор дорожек.
const id_edit_last = 120;
/// Кружок с камеры (#196): галочка, камера, угол, размер, зеркало.
const id_cam = 121;
const id_cam_dev = 122;
const id_cam_corner = 123;
const id_cam_size = 124;
const id_cam_mirror = 125;
const id_cam_res = 126;
const id_cam_preview = 127;
const id_cam_x = 128;
const id_cam_y = 129;
const id_cam_unit = 130;

// Пункты меню. Отдельный ряд номеров, чтобы не путать их с кнопками.
const id_menu_open_dir = 300;
const id_menu_exit = 301;
const id_menu_settings = 310;
const id_menu_about = 320;
const id_menu_boost = 321;
/// Меню «Язык»: смена сразу, без перезапуска.
/// Путь захвата в меню (#104, WGC): человек в окне тоже должен уметь выбрать
/// съёмку самого окна, а не только через ключ в командной строке.
const id_menu_grab_auto = 350;
const id_menu_grab_wgc = 351;
const id_menu_lang_ru = 330;
const id_menu_lang_en = 331;
const id_set_portable = 340;
const id_set_area_key = 341;
const id_set_listen = 342;
const id_set_boost = 343;
const id_set_pick = 344;
const id_set_follow = 345;
const id_set_motion = 346;
/// Язык окон (#100): два переключателя.
const id_set_lang_ru = 346;
const id_set_lang_en = 347;
/// Режим показа размера кадра (#193): минимализм / подробный.
const id_set_minimal = 348;
const id_set_detailed = 349;
/// Микрофон и проба (#22).
const id_mic = 118;
const id_probe = 119;
/// Частота, в которой пишется проба: та же, что у файла.
const mic_rate: u32 = 48_000;
/// Строки списка адресов: с запасом от остальных номеров.
const id_listen_base = 900;
/// Номера строк меню значка в трее. Далеко от прочих: они приходят тем же
/// путём, что и нажатия кнопок.
const id_tray_base = 800;

/// Сообщение о брошенных файлах.
const wm_dropfiles = 0x0233;

/// Поле, куда бросают файл. Координаты рабочей части окна.
const drop_zone_base = c.RECT{ .left = 214, .top = 464, .right = 510, .bottom = 502 };

/// Поле броска на текущем размере окна: едет вниз и растёт вширь.
fn dropZone() c.RECT {
    return .{
        .left = drop_zone_base.left,
        .top = drop_zone_base.top + grew_h,
        .right = drop_zone_base.right + grew_w,
        .bottom = drop_zone_base.bottom + grew_h,
    };
}

/// Подпись в поле для броска.
///
/// Одна строка: `DT_VCENTER` работает только с одной, а с двумя нижняя
/// уезжает под нижний край поля. Значит, длину надо держать — и держать
/// не на глаз: прежняя подпись «Бросьте файл — откроется в редакторе»
/// обрезалась с обоих концов, и заметно это было только глазами.
/// Влезает ли она, меряет стенд `ui-smoke` настоящим шрифтом.
pub const drop_text = "Бросьте файл в редактор";

/// Сколько места надо подписи и сколько ей отведено.
pub const DropFit = struct {
    need: i32 = 0,
    have: i32 = 0,

    pub fn fits(self: DropFit) bool {
        return self.need <= self.have;
    }
};

/// Померить подпись тем шрифтом, которым она рисуется.
pub fn dropLabelFit() DropFit {
    return textFit(lang.t(drop_text), drop_zone_base.right - drop_zone_base.left - 16);
}

/// Влезает ли подпись кнопки области вместе с самым длинным форматом.
///
/// Меряем самый длинный: «Записать область · 3840×2160». Если влез он —
/// влезут и остальные. Кнопка своя (BS_OWNERDRAW), подпись рисуется
/// вручную и обрезается многоточием молча: без замера это видно только
/// глазами и только у того, у кого DPI крупнее.
pub fn areaButtonFit() DropFit {
    var buf: [32]u8 = undefined;
    var line: [96]u8 = undefined;
    const longest = aspect.sizes[0];
    const text = std.fmt.bufPrint(&line, "{s} · {s}", .{
        lang.t("Область"),
        longest.label(&buf),
    }) catch lang.t("Область");
    // Меряем ту из двух подписей, что длиннее: без формата на кнопке стоит
    // «Записать область», и она тоже обязана влезть — первый заход про неё
    // забыл, и на снимке для страницы вышло «Записать облас…».
    const plain = lang.t("Записать область");
    const longer = if (textFit(plain, 0).need > textFit(text, 0).need) plain else text;
    // 212 — ширина кнопки; отдаём стрелке её поле и место под значок слева.
    return textFit(longer, 212 - drop_w - 40);
}

/// Ширина надписи угла MCP: от лампочки до кнопки «пуск/стоп».
pub const corner_label_w: i32 = 406;

/// Влезает ли самая длинная надпись угла (#86): с адресом интерфейса
/// и числом просьб она длиннее прежней «MCP 127.0.0.1:15599».
pub fn cornerFit() DropFit {
    return textFit(corner.longest_text, corner_label_w);
}

/// Подписи окна настроек и ширина, отведённая каждой. Список один
/// на окно и на стенд: «Обвести область и писать» и «Сервер MCP: адрес
/// и порт» при 125 % DPI обрезались до «…и», и глазами это заметили
/// не сразу (#86).
pub const SettingsLabel = struct { text: []const u8, width: i32 };
pub const settings_labels = [_]SettingsLabel{
    .{ .text = "Папка для записей", .width = 200 },
    .{ .text = "Имя файла: %d — дата, %t — время, %n — номер", .width = 400 },
    .{ .text = "Обвести область", .width = 200 },
    .{ .text = "MCP: адрес и порт", .width = 200 },
};

/// Померить подписи настроек тем шрифтом, которым они рисуются.
pub fn settingsLabelsFit(out: *[settings_labels.len]DropFit) []DropFit {
    // Меряем на языке окон: у английской подписи своя длина (#100).
    inline for (settings_labels, 0..) |l, i| out[i] = textFit(lang.t(l.text), l.width);
    return out[0..];
}

fn textFit(text: []const u8, have: i32) DropFit {
    const dc = c.CreateCompatibleDC(null);
    if (dc == null) return .{ .have = have };
    defer _ = c.DeleteDC(dc);

    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);

    var wide_buf: [128]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch return .{ .have = have };
    var size: c.SIZE = std.mem.zeroes(c.SIZE);
    _ = c.GetTextExtentPoint32W(dc, @ptrCast(&wide_buf), @intCast(n), &size);
    return .{ .need = size.cx, .have = have };
}
/// Номера строк в списке недавних. Берём с запасом, чтобы не столкнуться
/// с номерами кнопок.
const id_recent_base = 700;

// Поля окна настроек.
const id_set_dir = 330;
const id_set_browse = 331;
const id_set_template = 332;
const id_set_port = 333;
const id_set_serve = 334;
/// Галочка «оставаться в трее» в окне настроек.
const id_set_tray = 356;
/// Быстрый доступ с главного окна: та же галочка в меню и «свернуть сейчас».
const id_menu_tray_keep = 357;
const id_menu_tray_now = 358;
const id_set_ok = 335;
const id_set_cancel = 336;

const hotkey_record = 1;
const hotkey_pause = 2;
/// Сочетание «обвёл область и пишешь».
const hotkey_area = 3;
/// Шаблоны аннотаций при записи (#28): Ctrl+Alt+1, 2, 3.
const hotkey_template_base = 10;

// Числа модификаторов мы держим у себя, чтобы разбор сочетания оставался
// чистым. Здесь они встречаются с настоящими — и обязаны совпасть.
comptime {
    std.debug.assert(hotkey_mod.mod_alt == c.MOD_ALT);
    std.debug.assert(hotkey_mod.mod_ctrl == c.MOD_CONTROL);
    std.debug.assert(hotkey_mod.mod_shift == c.MOD_SHIFT);
    std.debug.assert(hotkey_mod.mod_win == c.MOD_WIN);
}

const wm_tray = c.WM_APP + 1;
/// Проба отзвучала: шлёт поток колонок, принимает окно.
const wm_probe_played = c.WM_APP + 41;
const timer_tick = 1;
const timer_frame = 2;
const timer_wave = 3;
const timer_probe = 4;

/// Состояние окна. Одно на процесс: окно тоже одно.
const App = struct {
    allocator: std.mem.Allocator,
    rec: recorder.Recorder,
    settings: recorder.Settings = .{},
    /// Что снимаем. `null` — весь экран.
    area: ?Rect = null,
    /// Остановить запись в этот момент (#107): просьба «пиши N секунд».
    /// Ноль — писать, пока не попросят остановить.
    stop_at_ns: u64 = 0,
    /// Качество и частота на одну запись — из просьбы MCP (#109).
    ///
    /// Именно на одну: «запиши это окно на 60 кадрах» не должно оставить
    /// программу на шестидесяти навсегда. Что человек выбрал в окне — то
    /// и остаётся в настройках.
    once_fps: ?u32 = null,
    once_preset: ?@TypeOf(@as(recorder.Settings, undefined).preset) = null,
    once_bitrate: ?u32 = null,
    once_gop: ?u32 = null,
    once_clicks: ?bool = null,
    /// Путь захвата на одну запись — из просьбы MCP.
    once_backend: ?capture.Backend = null,
    /// Путь захвата, выбранный в меню. Живёт в сеансе, а не в настройках:
    /// «снимать само окно» — решение про конкретную съёмку, и запоминать его
    /// навсегда значило бы удивлять при следующем запуске.
    prefs_backend: capture.Backend = .auto,
    /// Чем пишем прямо сейчас: частота этой записи (она могла прийти из
    /// просьбы и отличаться от настройки).
    recording_fps: u32 = 30,
    /// Имя и папка для одной записи — из просьбы MCP (#107). Пусто —
    /// шаблон и папка из настроек, как у человека.
    once_name: [128]u8 = @splat(0),
    once_name_len: usize = 0,
    once_dir: [settings_mod.max_path]u8 = @splat(0),
    once_dir_len: usize = 0,
    /// «Стоп» уже идёт: окно крутит вложенный цикл, пока поток записи
    /// закрывает файл (#102). Повторный «Стоп» в это время — пустой.
    stopping_now: bool = false,
    /// Закрыть окно, как только файл дописан: WM_CLOSE пришёл во время «Стоп».
    close_after_stop: bool = false,
    window_title: ?[]const u8 = null,

    /// Выбранное окно. `null` — окно не выбрано, снимаем экран или область.
    window_handle: c.HWND = null,
    /// Заголовок выбранного окна — для надписи в окне.
    window_name: [128]u8 = @splat(0),
    window_name_len: usize = 0,
    out_dir: []const u8 = "",
    last_path: [std.fs.max_path_bytes]u8 = undefined,
    last_path_len: usize = 0,
    counter: u32 = 1,

    hwnd: c.HWND = null,
    status: c.HWND = null,
    btn_record: c.HWND = null,
    btn_pause: c.HWND = null,
    btn_open: c.HWND = null,
    btn_open_dir: c.HWND = null,
    /// Выходим по-настоящему, а не прячемся в трей.
    ///
    /// Нужно потому, что «выход» из меню значка и «закрыть окно» приходят
    /// одним и тем же сообщением: без этого признака выйти из программы
    /// с включённым треем было бы нечем.
    really_quit: bool = false,
    /// Формат кадра для обводки. Свободно по умолчанию: все поля нулевые.
    frame_fmt: aspect.Choice = .{},
    /// Каким взглядом показан звук. Щелчок по полю ведёт по кругу.
    wave_view: spectrum.View = .wave,
    /// Как показывать спектрограмму: подробность и границы частот.
    spec: spectrum.Setup = .{},
    sl_detail: c.HWND = null,
    sl_top: c.HWND = null,
    btn_edit: c.HWND = null,
    chk_cursor: c.HWND = null,
    cb_fps: c.HWND = null,
    cb_preset: c.HWND = null,
    lbl_file: c.HWND = null,
    btn_area_rec: c.HWND = null,
    /// Фаза пульсации значков: та же, что у рамки, чтобы дышали в такт.
    pulse: u8 = 0,
    /// Состояние, в котором кнопки нарисованы сейчас.
    drawn_state: recorder.State = .idle,
    chk_sound: c.HWND = null,
    chk_system: c.HWND = null,
    chk_separate: c.HWND = null,
    lbl_sound_note: c.HWND = null,
    slider_gain: c.HWND = null,
    lbl_gain: c.HWND = null,
    /// Подпись «Микрофон»: её тоже надо двигать, когда окно растянули.
    lbl_mic: c.HWND = null,
    btn_server: c.HWND = null,
    lbl_server: c.HWND = null,
    /// Сервер для Claude Code. Сам не поднимается: только по кнопке.
    server: control.Server = .{},
    /// По какому адресу до сервера достучаться снаружи (#86). Считается
    /// при запуске сервера: спрашивать Windows на каждую перерисовку незачем.
    reach: [listen.max_text]u8 = @splat(0),
    reach_len: usize = 0,
    /// Положение ползунка усиления. Растягивает картинку, уровень не трогает.
    gain_pos: u8 = 0,
    /// Сколько раз в секунду обновляется экран, с которого пишем.
    /// Это потолок для числа разных кадров.
    refresh_hz: u32 = 0,
    /// Настройки, которые переживают перезапуск.
    prefs: settings_mod.Settings = .{},
    /// Где программа хранит своё: настройки, списки недавних.
    home: []const u8 = "",
    /// Недавние записи и просмотры.
    recent: recent_mod.Recent = .{},

    /// Запись начата сочетанием «обвёл и пишешь»: по окончании спросим имя.
    started_by_area_key: bool = false,
    sound_on: bool = false,
    /// Писать ли то, что идёт в колонки.
    system_on: bool = false,
    /// Микрофон и колонки — двумя дорожками.
    separate_on: bool = false,
    microphone: mic.Capture = .{},
    /// Выбор микрофона и проба (#22).
    cb_mic: c.HWND = null,
    btn_probe: c.HWND = null,
    mic_list: [devices.max_devices]devices.Device = @splat(.{}),
    mic_count: usize = 0,
    /// Кружок с камеры (#196): галочка, список камер, угол, размер, зеркало.
    chk_cam: c.HWND = null,
    cb_cam: c.HWND = null,
    cb_cam_corner: c.HWND = null,
    sl_cam_size: c.HWND = null,
    lbl_cam_size: c.HWND = null,
    lbl_cam_pct: c.HWND = null,
    chk_cam_mirror: c.HWND = null,
    chk_cam_preview: c.HWND = null,
    lbl_cam_hint: c.HWND = null,
    ed_cam_x: c.HWND = null,
    ed_cam_y: c.HWND = null,
    cb_cam_unit: c.HWND = null,
    lbl_cam_pos: c.HWND = null,
    /// Показывать позицию в точках кадра или в процентах.
    cam_px: bool = false,
    /// Круг «себя» спрятан кнопкой на пульте: в файл это не влияет.
    web_off: bool = false,
    cb_cam_res: c.HWND = null,
    cam_modes: [camera.max_modes]camera.Mode = @splat(.{ .width = 0, .height = 0 }),
    cam_mode_count: usize = 0,
    cam_list: [camera.max_devices]camera.Device = @splat(.{}),
    cam_count: usize = 0,
    /// Кадр камеры для окна-кружка на экране во время записи.
    self_buf: ?[]u8 = null,
    /// Что снимаем сейчас — экранные координаты: по ним ставится кружок.
    rec_src: Rect = .{ .width = 0, .height = 0 },
    probe: probe_mod.Probe = .{},
    probe_track: ?*sound_track.Track = null,
    probe_samples: std.ArrayList(i16) = .empty,
    probe_thread: ?std.Thread = null,
    /// Индикатор работал до пробы — после неё вернуть.
    meter_was_on: bool = false,
    /// MCP попросил автопанораму на одну запись (#29).
    follow_once: bool = false,
    tray_added: bool = false,
    tray_tip: [128]u8 = @splat(0),
};

var app: App = undefined;

/// Стандартные курсоры и значки задаются номером ресурса, а не адресом.
///
/// В заголовке это макрос `MAKEINTRESOURCE`, который translate-c не переносит,
/// и подсунуть номер как указатель нельзя: 32515 — нечётный «адрес», и Zig
/// в безопасном режиме честно падает на проверке выравнивания. Поэтому
/// объявляем те же функции Windows с целочисленным параметром.
const loadCursorById = @extern(
    *const fn (?*anyopaque, usize) callconv(.winapi) ?*anyopaque,
    .{ .name = "LoadCursorW" },
);
const loadIconById = @extern(
    *const fn (?*anyopaque, usize) callconv(.winapi) ?*anyopaque,
    .{ .name = "LoadIconW" },
);

/// Та же ловушка с выравниванием, что у курсоров в редакторе: дескриптор
/// курсора — номер в таблице ядра, а не адрес, и приводить его к указателю
/// Zig нельзя. Объявляем `SetCursor` так, чтобы приводить было нечего.
const setCursorRaw = @extern(
    *const fn (?*anyopaque) callconv(.winapi) ?*anyopaque,
    .{ .name = "SetCursor" },
);
/// И контекст рисования из `WM_CTLCOLORSTATIC` — тоже число, а не указатель.
const setTextColorRaw = @extern(
    *const fn (usize, c.COLORREF) callconv(.winapi) c.COLORREF,
    .{ .name = "SetTextColor" },
);
const setBkColorRaw = @extern(
    *const fn (usize, c.COLORREF) callconv(.winapi) c.COLORREF,
    .{ .name = "SetBkColor" },
);

/// Номера из заголовков Windows, не менялись с девяностых.
pub const idc_arrow = 32512;
const idc_cross = 32515;
const idi_information = 32516;

/// Номер нашего значка в ресурсах exe (см. assets/zigrec.rc). Один и тот же
/// значок берут проводник, окно и трей — иначе они разъедутся.
const idi_app = 1;

/// Положить дескриптор Windows в поле-указатель.
///
/// Дескрипторы окон, курсоров и значков — не адреса, а номера в таблицах ядра,
/// и выровнены они как попало. Любое приведение через `@alignCast` на них
/// падает в безопасном режиме. Копируем биты как есть: это ровно то, что делает
/// C, и единственный честный способ положить не-указатель в поле-указатель.
pub fn putHandle(field: anytype, value: ?*anyopaque) void {
    const raw: usize = @intFromPtr(value);
    @memcpy(std.mem.asBytes(field), std.mem.asBytes(&raw));
}

pub fn setSystemCursor(field: anytype, id: usize) void {
    putHandle(field, loadCursorById(null, id));
}

fn setSystemIcon(field: anytype, id: usize) void {
    putHandle(field, loadIconById(null, id));
}

/// Наш значок из ресурсов exe. Если его вдруг нет — берём системный,
/// чтобы окно всё равно открылось: значок не повод не запуститься.
pub fn setAppIcon(field: anytype) void {
    const module = c.GetModuleHandleW(null);
    const icon = loadIconById(@ptrCast(module), idi_app);
    if (icon) |got| {
        putHandle(field, got);
    } else {
        setSystemIcon(field, idi_information);
    }
}

/// Спрятать своё консольное окно.
///
/// Программа собрана как консольная, чтобы работали команды и коды возврата.
/// Но у окон консоль лишняя: при запуске с ярлыка она мигает чёрным
/// прямоугольником рядом, а при запуске редактора из окна записи просто
/// висит пустая.
///
/// Прячем только свою: если нас запустили из чужого терминала, прятать его
/// мы не имеем права.
pub fn hideOwnConsole() void {
    if (builtin.os.tag != .windows) return;
    if (c.GetConsoleWindow()) |console| {
        var console_pid: c.DWORD = 0;
        _ = c.GetWindowThreadProcessId(console, &console_pid);
        if (console_pid == c.GetCurrentProcessId()) _ = c.ShowWindow(console, c.SW_HIDE);
    }
}

pub fn wide(comptime s: []const u8) [:0]const u16 {
    return std.unicode.utf8ToUtf16LeStringLiteral(s);
}

/// Записать текст в надпись — но только если он изменился.
///
/// Проверка не ради экономии вызовов. Каждая запись текста заставляет Windows
/// стереть фон надписи и нарисовать её заново, а такт окна идёт пять раз
/// в секунду. Безусловная запись превращала неподвижную строку состояния
/// в мигающую: при удалённой работе каждая такая перерисовка ещё и уезжает
/// по сети как изменение картинки.
pub fn setText(hwnd: c.HWND, text: []const u8) void {
    var buf: [512]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&buf, text) catch return;
    buf[n] = 0;
    if (sameText(hwnd, buf[0..n])) return;
    _ = c.SetWindowTextW(hwnd, @ptrCast(&buf));
}

/// Совпадает ли текст окна с тем, что собираются написать.
fn sameText(hwnd: c.HWND, want: []const u16) bool {
    var current: [512]u16 = undefined;
    const got = c.GetWindowTextW(hwnd, @ptrCast(&current), @intCast(current.len));
    if (got < 0) return false;
    const have: usize = @intCast(got);
    if (have != want.len) return false;
    return std.mem.eql(u16, current[0..have], want);
}

/// Кнопка. Номер ставим отдельным вызовом, а не через параметр меню:
/// туда Windows ждёт указатель, и малый номер вроде 101 — это невыровненный
/// адрес, на котором Zig честно падает.
pub fn button(parent: c.HWND, comptime text: []const u8, id: c_int, x: i32, y: i32, w: i32, h: i32, style: u32) c.HWND {
    const hwnd = c.CreateWindowExW(
        0,
        wide("BUTTON"),
        lang.tw(text),
        @as(c.DWORD, @bitCast(@as(u32, c.WS_CHILD | c.WS_VISIBLE | c.WS_TABSTOP) | style)),
        x,
        y,
        w,
        h,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
    // GWLP_ID = -12
    _ = c.SetWindowLongPtrW(hwnd, -12, id);
    return hwnd;
}

/// Подпись рядом с элементом.
/// Сообщения ползунка. В заголовке это `WM_USER + N`, и мы пишем их так же:
/// числами их значения ничего не сказали бы читателю.
/// Номер ползунка усиления. Нужен стенду снимка: он двигает ползунок так
/// же, как человек, а найти орган управления без номера нечем.
pub const id_gain_slider = 353;
/// Ползунки спектрограммы: подробность и верхняя частота.
///
/// Видны только в режиме спектрограммы: в осциллограмме и огибающей им
/// нечего настраивать, а занятое место — это место поля звука.
pub const id_spec_detail = 354;
pub const id_spec_top = 355;

const tbm_getpos = c.WM_USER + 0;
const tbm_setpos = c.WM_USER + 5;
const tbm_setrange = c.WM_USER + 6;
const tbm_setpagesize = c.WM_USER + 21;
const tbm_setlinesize = c.WM_USER + 4;
/// Ползунок с делениями под ним.
const tbs_autoticks = 0x0001;

/// Ползунок усиления. Системный элемент, а не свой рисунок: он уже умеет
/// клавиатуру, колесо мыши и выглядит как везде в Windows.
fn gainSlider(parent: c.HWND, x: i32, y: i32, w: i32, h: i32) c.HWND {
    // Класс ползунка живёт в comctl32 и появляется только после этого вызова.
    var icc = std.mem.zeroes(c.INITCOMMONCONTROLSEX);
    icc.dwSize = @sizeOf(c.INITCOMMONCONTROLSEX);
    icc.dwICC = c.ICC_BAR_CLASSES;
    _ = c.InitCommonControlsEx(&icc);

    const hwnd = c.CreateWindowExW(
        0,
        wide("msctls_trackbar32"),
        wide(""),
        c.WS_CHILD | c.WS_VISIBLE | c.WS_TABSTOP | tbs_autoticks,
        x,
        y,
        w,
        h,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
    // Деление на каждое положение: шагов всего семь, и каждый виден.
    _ = c.SendMessageW(hwnd, tbm_setrange, 1, @as(c.LPARAM, gain.max_pos) << 16);
    _ = c.SendMessageW(hwnd, tbm_setpagesize, 0, 1);
    _ = c.SendMessageW(hwnd, tbm_setpos, 1, 0);
    // Номер задаём после создания: в само создание его кладут полем-указателем
    // (`HMENU`), а маленькое число туда положить нельзя — Zig падает на
    // проверке выравнивания. Та же ловушка, что с `HWND_TOPMOST`.
    _ = c.SetWindowLongPtrW(hwnd, gwlp_id, id_gain_slider);
    return hwnd;
}

/// Ползунок живёт только вместе со звуком: усиливать выключенное нечего.
fn setGainEnabled(on: bool) void {
    const flag: c.BOOL = if (on) 1 else 0;
    _ = c.EnableWindow(app.slider_gain, flag);
    _ = c.EnableWindow(app.lbl_gain, flag);
}

fn label(parent: c.HWND, comptime text: []const u8, x: i32, y: i32, w: i32, h: i32) c.HWND {
    return c.CreateWindowExW(
        0,
        wide("STATIC"),
        lang.tw(text),
        c.WS_CHILD | c.WS_VISIBLE,
        x,
        y,
        w,
        h,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
}

/// Выпадающий список без поля ввода.
fn combo(parent: c.HWND, id: c_int, x: i32, y: i32, w: i32, h: i32) c.HWND {
    const hwnd = c.CreateWindowExW(
        0,
        wide("COMBOBOX"),
        wide(""),
        @as(c.DWORD, @bitCast(@as(u32, c.WS_CHILD | c.WS_VISIBLE | c.WS_TABSTOP | c.CBS_DROPDOWNLIST))),
        x,
        y,
        w,
        h,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
    _ = c.SetWindowLongPtrW(hwnd, -12, id);
    return hwnd;
}

fn addItem(combo_hwnd: c.HWND, text: []const u8) void {
    var buf: [64]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&buf, text) catch return;
    buf[n] = 0;
    _ = c.SendMessageW(combo_hwnd, c.CB_ADDSTRING, 0, @bitCast(@intFromPtr(&buf)));
}

pub fn applyFont(hwnd: c.HWND) void {
    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    _ = c.SendMessageW(hwnd, c.WM_SETFONT, @intFromPtr(font), 1);
}

/// Ползунок с делениями: столько-то положений, деление на каждом.
///
/// Отдельно от `gainSlider`: у того свои пределы и своя подпись, и
/// сращивать их ради экономии десяти строк значило бы каждый раз думать,
/// какой из двух смыслов сейчас.
fn stepSlider(parent: c.HWND, id: c_int, x: i32, y: i32, w: i32, h: i32, steps: i32, at: i32) c.HWND {
    var icc = std.mem.zeroes(c.INITCOMMONCONTROLSEX);
    icc.dwSize = @sizeOf(c.INITCOMMONCONTROLSEX);
    icc.dwICC = c.ICC_BAR_CLASSES;
    _ = c.InitCommonControlsEx(&icc);

    const hwnd = c.CreateWindowExW(
        0,
        wide("msctls_trackbar32"),
        wide(""),
        c.WS_CHILD | c.WS_TABSTOP | tbs_autoticks,
        x,
        y,
        w,
        h,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
    _ = c.SendMessageW(hwnd, tbm_setrange, 1, @as(c.LPARAM, steps) << 16);
    _ = c.SendMessageW(hwnd, tbm_setpagesize, 0, 1);
    _ = c.SendMessageW(hwnd, tbm_setpos, 1, at);
    _ = c.SetWindowLongPtrW(hwnd, gwlp_id, id);
    applyFont(hwnd);
    return hwnd;
}

/// Маленькое поле для числа: левый верхний угол кружка в точках или процентах.
fn smallEdit(parent: c.HWND, id: c_int, x: i32, y: i32, w: i32) c.HWND {
    const hwnd = c.CreateWindowExW(
        c.WS_EX_CLIENTEDGE,
        wide("EDIT"),
        wide(""),
        c.WS_CHILD | c.WS_VISIBLE | c.WS_TABSTOP | c.ES_NUMBER | c.ES_RIGHT,
        x,
        y,
        w,
        24,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
    _ = c.SetWindowLongPtrW(hwnd, gwlp_id, id);
    applyFont(hwnd);
    return hwnd;
}

/// Показать позицию кружка в выбранных единицах.
fn showCamPos() void {
    const r = previewRect();
    const d = bubble.diameterFor(r.width, r.height, app.prefs.cam_size);
    const at = if (app.prefs.cam_fx >= 0)
        bubble.Placement{
            .x = @divTrunc(app.prefs.cam_fx * @as(i32, @intCast(r.width)), 1000),
            .y = @divTrunc(app.prefs.cam_fy * @as(i32, @intCast(r.height)), 1000),
            .diameter = d,
        }
    else
        bubble.layout(r.width, r.height, app.prefs.cam_size, app.prefs.cam_margin, app.prefs.cam_corner);
    var buf: [16]u8 = undefined;
    if (app.cam_px) {
        setText(app.ed_cam_x, std.fmt.bufPrint(&buf, "{d}", .{at.x}) catch "");
        setText(app.ed_cam_y, std.fmt.bufPrint(&buf, "{d}", .{at.y}) catch "");
    } else {
        const px = @divTrunc(at.x * 1000, @as(i32, @intCast(r.width)));
        const py = @divTrunc(at.y * 1000, @as(i32, @intCast(r.height)));
        setText(app.ed_cam_x, std.fmt.bufPrint(&buf, "{d}", .{@divTrunc(px, 10)}) catch "");
        setText(app.ed_cam_y, std.fmt.bufPrint(&buf, "{d}", .{@divTrunc(py, 10)}) catch "");
    }
}

/// Взяли число из полей: перевести в доли и поставить кружок туда.
fn applyCamPos() void {
    const r = previewRect();
    if (r.width == 0) return;
    var buf: [16]u8 = undefined;
    const x_text = getText(app.ed_cam_x, &buf);
    const x = std.fmt.parseInt(i32, x_text, 10) catch return;
    var buf2: [16]u8 = undefined;
    const y_text = getText(app.ed_cam_y, &buf2);
    const y = std.fmt.parseInt(i32, y_text, 10) catch return;

    const fx = if (app.cam_px)
        @divTrunc(x * 1000, @as(i32, @intCast(r.width)))
    else
        x * 10;
    const fy = if (app.cam_px)
        @divTrunc(y * 1000, @as(i32, @intCast(r.height)))
    else
        y * 10;
    app.prefs.cam_fx = std.math.clamp(fx, 0, 1000);
    app.prefs.cam_fy = std.math.clamp(fy, 0, 1000);
    _ = settings_mod.save(&app.prefs, app.home);
    syncCamPreview();
}

/// Текст поля в буфер вызывающего.
fn getText(h: c.HWND, buf: []u8) []const u8 {
    var wide_buf: [32]u16 = undefined;
    const n = c.GetWindowTextW(h, @ptrCast(&wide_buf), @intCast(wide_buf.len));
    if (n <= 0) return "";
    var out: [64]u8 = undefined;
    const len = std.unicode.utf16LeToUtf8(&out, wide_buf[0..@intCast(n)]) catch return "";
    @memcpy(buf[0..len], out[0..len]);
    return buf[0..len];
}

/// Ползунок диапазона «от и до» с шагом в единицу: размер кружка, где/// каждая единица — процент высоты кадра.
fn rangeSlider(parent: c.HWND, id: c_int, x: i32, y: i32, w: i32, h: i32, from_: i32, to: i32) c.HWND {
    var icc = std.mem.zeroes(c.INITCOMMONCONTROLSEX);
    icc.dwSize = @sizeOf(c.INITCOMMONCONTROLSEX);
    icc.dwICC = c.ICC_BAR_CLASSES;
    _ = c.InitCommonControlsEx(&icc);

    const hwnd = c.CreateWindowExW(
        0,
        wide("msctls_trackbar32"),
        wide(""),
        c.WS_CHILD | c.WS_TABSTOP | tbs_autoticks,
        x,
        y,
        w,
        h,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
    _ = c.SendMessageW(hwnd, tbm_setrange, 1, (@as(c.LPARAM, to) << 16) | @as(c.LPARAM, @intCast(from_)));
    _ = c.SendMessageW(hwnd, tbm_setpagesize, 0, 1);
    _ = c.SendMessageW(hwnd, tbm_setlinesize, 0, 1);
    _ = c.SendMessageW(hwnd, tbm_setpos, 1, from_);
    _ = c.SetWindowLongPtrW(hwnd, gwlp_id, id);
    applyFont(hwnd);
    return hwnd;
}

/// Показать ползунки спектрограммы или спрятать их вместе с усилением.
fn showSpecSliders() void {
    const on = app.wave_view == .spectrogram and app.sound_on;
    _ = c.ShowWindow(app.sl_detail, if (on) c.SW_SHOW else c.SW_HIDE);
    _ = c.ShowWindow(app.sl_top, if (on) c.SW_SHOW else c.SW_HIDE);
    // Усиление и ползунки спектрограммы делят одно место: показывать их
    // вместе некуда, а прятать усиление совсем нельзя — оно нужно и здесь.
    _ = c.ShowWindow(app.slider_gain, if (on) c.SW_HIDE else c.SW_SHOW);
    _ = c.ShowWindow(app.lbl_gain, if (on) c.SW_HIDE else c.SW_SHOW);
}

/// Прочитать положения ползунков в настройки спектрограммы.
fn readSpecSliders() void {
    // Подробность: от короткого окна (грубо, но видно каждый щелчок) до
    // длинного (тонко по частоте, но размазано по времени). Шаг вдвое —
    // на слух и на глаз это и есть «заметно подробнее».
    const detail = c.SendMessageW(app.sl_detail, tbm_getpos, 0, 0);
    const steps = std.math.clamp(detail, 0, 6);
    app.spec.window = @as(usize, 128) << @intCast(steps);

    // Верх диапазона: от 1 кГц (весь голос крупно) до 20 кГц (всё, что
    // слышно). Низ не трогаем: ниже шестидесяти герц у микрофона гул.
    const top = c.SendMessageW(app.sl_top, tbm_getpos, 0, 0);
    app.spec.high = switch (std.math.clamp(top, 0, 5)) {
        0 => 1000,
        1 => 2000,
        2 => 4000,
        3 => 8000,
        4 => 12000,
        else => 20000,
    };
}

/// Переставить то, что тянется вместе с окном.
///
/// Двигаем НЕ всё подряд: кнопки и списки остаются на своих местах —
/// растягивать кнопку «Записать экран» незачем, от этого она не станет
/// удобнее. Тянется то, чему место действительно нужно: поле звука (его
/// рисуем сами), строка состояния и то, что стоит ниже поля, — иначе оно
/// осталось бы висеть посреди окна.
fn layoutStretchy(hwnd: c.HWND) void {
    _ = hwnd;
    // Строка состояния шире — в ней длинные пути и сообщения.
    if (app.status) |h| _ = c.MoveWindow(h, 14, 14, 480 + grew_w, 40, 1);

    // Ряды ниже поля звука едут вниз на ту же прибавку.
    //
    // Список должен быть ПОЛНЫМ. Первый заход перечислил половину, и
    // остальные — уголок MCP, кнопки «пуск» и «?» — остались на месте:
    // разросшееся поле звука легло поверх них, и в окне оказалось три
    // надписи «MCP off» на разной высоте. Забытый здесь орган — это
    // орган, который окажется под полем.
    const below = [_]struct { h: ?c.HWND, x: i32, y: i32, w: i32, hi: i32 }{
        .{ .h = app.lbl_gain, .x = 14, .y = 328, .w = 90, .hi = 20 },
        .{ .h = app.slider_gain, .x = 106, .y = 322, .w = 320 + grew_w, .hi = 30 },
        .{ .h = app.sl_detail, .x = 106, .y = 322, .w = 150, .hi = 30 },
        .{ .h = app.sl_top, .x = 270, .y = 322, .w = 156 + grew_w, .hi = 30 },
        .{ .h = app.lbl_sound_note, .x = 14, .y = 362, .w = 496 + grew_w, .hi = 20 },
        .{ .h = app.lbl_mic, .x = 14, .y = 404, .w = 90, .hi = 20 },
        .{ .h = app.cb_mic, .x = 106, .y = 400, .w = 300 + grew_w, .hi = 240 },
        .{ .h = app.btn_probe, .x = 414 + grew_w, .y = 399, .w = 92, .hi = 26 },
        .{ .h = app.lbl_server, .x = 34, .y = 436, .w = corner_label_w + grew_w, .hi = 20 },
        .{ .h = app.btn_server, .x = 446 + grew_w, .y = 432, .w = 28, .hi = 24 },
        // Кнопки без своих полей берём по номеру.
        .{ .h = c.GetDlgItem(app.hwnd, id_server_help), .x = 478 + grew_w, .y = 432, .w = 28, .hi = 24 },
        .{ .h = c.GetDlgItem(app.hwnd, id_editor), .x = 14, .y = 470, .w = 190, .hi = 30 },
        // Кружок с камеры: два своих ряда под редактором.
        .{ .h = app.chk_cam, .x = 14, .y = 506, .w = 150, .hi = 24 },
        .{ .h = app.cb_cam, .x = 170, .y = 502, .w = 240, .hi = 200 },
        .{ .h = app.cb_cam_corner, .x = 416, .y = 502, .w = 94, .hi = 200 },
        .{ .h = app.lbl_cam_size, .x = 14, .y = 538, .w = 52, .hi = 20 },
        .{ .h = c.GetDlgItem(app.hwnd, id_cam_size), .x = 70, .y = 532, .w = 140, .hi = 30 },
        .{ .h = app.lbl_cam_pct, .x = 216, .y = 538, .w = 40, .hi = 20 },
        .{ .h = app.chk_cam_mirror, .x = 258, .y = 536, .w = 90, .hi = 24 },
        .{ .h = app.cb_cam_res, .x = 354, .y = 530, .w = 162, .hi = 200 },
        .{ .h = app.chk_cam_preview, .x = 14, .y = 562, .w = 156, .hi = 24 },
        .{ .h = app.lbl_cam_hint, .x = 176, .y = 566, .w = 338, .hi = 20 },
        .{ .h = app.ed_cam_x, .x = 76, .y = 592, .w = 52, .hi = 24 },
        .{ .h = app.ed_cam_y, .x = 132, .y = 592, .w = 52, .hi = 24 },
        .{ .h = app.cb_cam_unit, .x = 188, .y = 590, .w = 86, .hi = 200 },
        .{ .h = app.lbl_cam_pos, .x = 14, .y = 596, .w = 58, .hi = 20 },
    };
    for (below) |item| {
        if (item.h) |h| _ = c.MoveWindow(h, item.x, item.y + grew_h, item.w, item.hi, 1);
    }
}

/// Куда писать по умолчанию: `Видео\ZigRecStudio` в профиле пользователя.
pub fn defaultDir(allocator: std.mem.Allocator) ![]const u8 {
    var wide_home: [512]u16 = undefined;
    const n = c.GetEnvironmentVariableW(wide("USERPROFILE"), &wide_home, wide_home.len);
    if (n == 0 or n >= wide_home.len) return try allocator.dupe(u8, ".");
    var home: [1024]u8 = undefined;
    const len = std.unicode.utf16LeToUtf8(&home, wide_home[0..n]) catch
        return try allocator.dupe(u8, ".");
    const dir = try std.fmt.allocPrint(allocator, "{s}\\Videos\\ZigRecStudio", .{home[0..len]});
    // Каталог создаём через Windows: он сам разберётся с уже существующим
    // и не потребует тащить сюда интерфейс ввода-вывода.
    var wide_dir: [1024]u16 = undefined;
    const dn = std.unicode.utf8ToUtf16Le(&wide_dir, dir) catch return dir;
    wide_dir[dn] = 0;
    _ = c.CreateDirectoryW(@ptrCast(&wide_dir), null);
    return dir;
}

fn nextPath(out: []u8) ![]const u8 {
    var name_buf: [128]u8 = undefined;
    // Шаблон — из настроек или из просьбы на эту запись (#107); папка —
    // так же. Просьба действует один раз: следующая запись снова пойдёт
    // по настройкам, иначе сказанное однажды меняло бы программу навсегда.
    const template = if (app.once_name_len > 0) app.once_name[0..app.once_name_len] else app.prefs.nameTemplate();
    const name = try recorder.buildName(
        &name_buf,
        template,
        recorder.DateTime.now(),
        app.counter,
    );
    const dir = if (app.once_dir_len > 0)
        app.once_dir[0..app.once_dir_len]
    else if (app.prefs.dir().len > 0)
        app.prefs.dir()
    else
        app.out_dir;
    return std.fmt.bufPrint(out, "{s}\\{s}", .{ dir, name });
}

fn startRecording() void {
    if (app.rec.isBusy()) return;
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = nextPath(&path_buf) catch return;
    @memcpy(app.last_path[0..path.len], path);
    app.last_path_len = path.len;

    const src: source.Source = chosenSource();
    // Файл проверяем до захвата: занятый плеером файл — частая причина,
    // и узнать о ней надо сразу, а не в конце записи.
    errors.ensureWritable(path) catch |err| {
        setText(app.status, errors.explain(err));
        return;
    };
    // Проверка создаёт файл; если запись потом не начнётся, в папке останется
    // пустой mp4. Убираем его сразу — кодировщик создаст файл заново.
    errors.removeIfEmpty(path);
    // Галочка звука — это не только индикатор: с ней звук идёт и в файл.
    app.settings.sound = app.sound_on;
    app.settings.system_sound = app.system_on;
    app.settings.separate_sound = app.separate_on;
    app.settings.setMicDevice(app.prefs.micDevice());
    // Кружок с камеры: камера одна на запись, выбор — из настроек.
    app.settings.camera = app.prefs.cam_on;
    app.settings.setCamDevice(app.prefs.camDevice());
    app.settings.cam_size = app.prefs.cam_size;
    app.settings.cam_margin = app.prefs.cam_margin;
    app.settings.cam_corner = app.prefs.cam_corner;
    app.settings.cam_mirror = app.prefs.cam_mirror;
    app.settings.cam_border = app.prefs.cam_border;
    app.settings.cam_w = app.prefs.cam_w;
    app.settings.cam_h = app.prefs.cam_h;
    app.settings.cam_fx = app.prefs.cam_fx;
    app.settings.cam_fy = app.prefs.cam_fy;
    // Автопанорама — из настроек или из просьбы MCP на эту запись.
    app.settings.follow = app.prefs.follow_cursor or app.follow_once;
    app.follow_once = false;
    // Просьба могла назвать качество и частоту только для этой записи (#109):
    // берём копию настроек и правим её, а не сами настройки.
    var use = app.settings;
    if (app.once_fps) |n| use.fps = n;
    if (app.once_preset) |p| use.preset = p;
    if (app.once_bitrate) |n| use.bitrate_kbps = n;
    if (app.once_gop) |n| use.gop = n;
    if (app.once_clicks) |on| use.clicks = on;
    // Из меню — если просьба MCP не назвала своего пути. WGC умеет снимать
    // только окно: для экрана и области он не годится, и подменять выбор
    // человека молча нельзя — оставляем обычный путь.
    if (app.prefs_backend == .wgc and src == .window) use.backend = .wgc;
    if (app.once_backend) |b| use.backend = b;
    // Область или окно поперёк двух мониторов: DXGI дублирует один выход и
    // второй половины не отдаст. Видно это заранее, поэтому и путь, и размер
    // кадра сразу берут GDI — тот снимает стол одним куском.
    use.cross_monitor = false;
    if (src != .window and use.backend != .wgc) {
        // Тот же признак, что в движке записи: монитор по области не нашёлся —
        // значит она через стык, и её честно снимет GDI.
        if (source.rectOf(src)) |a| use.cross_monitor = source.monitorOf(a) == null else |_| {}
    }
    app.once_fps = null;
    app.once_preset = null;
    app.once_bitrate = null;
    app.once_gop = null;
    app.once_clicks = null;
    app.once_backend = null;
    app.recording_fps = use.fps;
    // Превью — до захвата: иначе оно попадёт в первый кадр, а камера
    // окажется занята дважды. Закрытие не ждёт камеру: движок сам
    // дождётся, когда она освободится.
    cam_preview.close();
    app.rec_src = chosenRect() orelse recordScreen();
    app.self_buf = app.allocator.alloc(u8, 1920 * 1080 * 4) catch null;
    app.rec.start(path, src, use) catch |err| {
        setText(app.status, errors.explain(err));
        syncCamPreview();
        return;
    };
    app.counter += 1;
    // Имя и папка на одну запись израсходованы.
    app.once_name_len = 0;
    app.once_dir_len = 0;
    showRemote();
    setText(app.btn_record, lang.t("Стоп"));
    _ = c.EnableWindow(app.btn_pause, 1);
    // Рамка нужна только для куска экрана: весь экран обводить нечего.
    // Для выбранного окна она тоже нужна — по ней видно, что пишется
    // именно оно, а не то, что под ним.
    if (chosenRect()) |a| frame_overlay.show(a);
    // «Тянуть за рамку» — только у области. У окна место диктует само окно,
    // и перетаскивание там смысла не имеет. Ставим после `show`: он внутри
    // прячет рамку и сбрасывает хозяина.
    frame_overlay.setOwner(if (app.area != null) app.hwnd else null);
    // Пунктиру нужен свой такт, чаще, чем обновление строки состояния.
    _ = c.SetTimer(app.hwnd, timer_frame, 50, null);
}

fn stopRecording() void {
    if (!app.rec.isBusy()) return;
    // Второй «Стоп» (кнопка, клавиша, пульт, MCP), пока закрывается файл.
    if (app.stopping_now) return;
    app.stopping_now = true;
    defer app.stopping_now = false;
    app.started_by_area_key = false;
    remote_win.hide();
    frame_overlay.hide();
    // Кнопки гаснут на время закрытия файла: «Записать» поверх
    // недописанного файла — дорога к новому #101.
    _ = c.EnableWindow(app.btn_record, 0);
    _ = c.EnableWindow(app.btn_area_rec, 0);
    _ = c.EnableWindow(app.btn_pause, 0);
    setText(app.status, lang.t("останавливаюсь: закрываю файл…"));
    app.rec.requestStop();
    pumpUntilIdle();
    app.rec.reap();
    live_bubble.hide();
    if (app.self_buf) |b| app.allocator.free(b);
    app.self_buf = null;
    // Запись закончилась — камера снова свободна, превью возвращается.
    syncCamPreview();
    _ = c.KillTimer(app.hwnd, timer_frame);
    app.stop_at_ns = 0;
    setText(app.btn_record, recordLabel());
    setText(app.btn_pause, lang.t("Пауза"));
    _ = c.EnableWindow(app.btn_record, 1);
    _ = c.EnableWindow(app.btn_area_rec, 1);
    _ = c.EnableWindow(app.btn_pause, 0);
    _ = c.EnableWindow(app.btn_open, 1);
    _ = c.EnableWindow(app.btn_edit, 1);
    rememberRecording();
    if (app.close_after_stop) {
        app.close_after_stop = false;
        _ = c.PostMessageW(app.hwnd, c.WM_CLOSE, 0, 0);
    }
}

/// Дождаться конца записи, не замораживая окно (#102).
///
/// Раньше «Стоп» делал `join` потока записи прямо в потоке окна, а поток
/// записи в это время закрывал файл: `Finalize` кодировщика и перенос
/// `moov` в начало — на часовой записи секунды, и Windows писала «Не
/// отвечает». Вместо `join` — вложенный цикл сообщений, как у модального
/// диалога: окно перерисовывается, таймер тикает, сервер MCP получает
/// ответы, а обращение потока записи к окну не становится взаимной
/// блокировкой (#101). `WM_QUIT`, если пришёл, возвращаем главному циклу.
fn pumpUntilIdle() void {
    var msg: c.MSG = undefined;
    var quit_code: ?c.WPARAM = null;
    while (app.rec.state() != .idle) {
        _ = c.MsgWaitForMultipleObjects(0, null, 0, 50, c.QS_ALLINPUT);
        while (c.PeekMessageW(&msg, null, 0, 0, c.PM_REMOVE) != 0) {
            if (msg.message == c.WM_QUIT) {
                quit_code = msg.wParam;
                continue;
            }
            if (c.IsDialogMessageW(app.hwnd, &msg) != 0) continue;
            _ = c.TranslateMessage(&msg);
            _ = c.DispatchMessageW(&msg);
        }
    }
    if (quit_code) |q| c.PostQuitMessage(@intCast(q));
}

/// Записанный файл попадает в «Недавно записанные».
///
/// Сохраняем сразу, а не при выходе: программу закрывают и через диспетчер
/// задач, и выключением машины, а список должен пережить и это.
fn rememberRecording() void {
    if (app.last_path_len == 0) return;
    app.recent.recorded.add(app.last_path[0..app.last_path_len]);
    _ = recent_mod.save(&app.recent, app.home);
    rebuildMenu(app.hwnd);
}

fn togglePause() void {
    if (!app.rec.isBusy()) return;
    app.rec.pause();
}

/// При запуске последней записью считается свежая из «Недавних», если файл на
/// месте (#127): иначе «Открыть запись» и «Редактировать» были выключены до
/// первой записи в сеансе, и вчерашний файл открывался только через меню.
fn adoptLastRecording() void {
    if (app.recent.recorded.count == 0) return;
    const path = app.recent.recorded.at(0);
    if (path.len == 0 or path.len > app.last_path.len or !recent_mod.onDisk(path)) return;
    @memcpy(app.last_path[0..path.len], path);
    app.last_path_len = path.len;
    _ = c.EnableWindow(app.btn_open, 1);
    _ = c.EnableWindow(app.btn_edit, 1);
}

/// Последнюю запись — в редактор дорожек рядом с «Открыть запись»: чаще
/// всего после записи её режут, а не смотрят, и путь через «Недавние» или
/// перетаскивание файла в окно — лишние три шага.
fn editLastFile() void {
    if (app.last_path_len == 0) return;
    const path = app.last_path[0..app.last_path_len];
    if (!recent_mod.onDisk(path)) {
        setText(app.status, lang.t("файла нет на месте"));
        return;
    }
    openEditorWith(path);
}

fn openLastFile() void {
    if (app.last_path_len == 0) return;
    var buf: [std.fs.max_path_bytes]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&buf, app.last_path[0..app.last_path_len]) catch return;
    buf[n] = 0;
    _ = c.ShellExecuteW(null, wide("open"), @ptrCast(&buf), null, null, c.SW_SHOWNORMAL);
}

/// Открыть папку записей в проводнике.
///
/// Берём ту же папку, в которую пишем, а не «последнюю запись»: кнопка
/// должна работать и до первой записи — за вчерашним файлом идут именно
/// туда. Если папки ещё нет (первый запуск, ничего не писали), создаём её
/// тем же способом, что и запись: открыть несуществующую папку нельзя, а
/// разводить руками из-за этого не за чем.
fn openOutDir() void {
    const dir = if (app.prefs.dir().len > 0) app.prefs.dir() else app.out_dir;
    if (dir.len == 0) {
        setText(app.status, lang.t("папка записей не задана: откройте «Настройки»"));
        return;
    }
    ensureDir(dir);

    var buf: [std.fs.max_path_bytes]u16 = undefined;
    if (buf.len < 2) return;
    const n = std.unicode.utf8ToUtf16Le(buf[0 .. buf.len - 1], dir) catch return;
    buf[n] = 0;
    _ = c.ShellExecuteW(null, wide("open"), @ptrCast(&buf), null, null, c.SW_SHOWNORMAL);

    var say: [std.fs.max_path_bytes + 64]u8 = undefined;
    setText(app.status, lang.print(&say, "папка записей открыта: {s}", .{dir}) catch lang.t("папка записей открыта"));
}

/// Номер монитора, на котором лежит источник: для области справа — правый.
///
/// Область и окно номера не несут, и раньше подписи и частота брались у
/// выбранного монитора — а он у окна записи всегда нулевой. Из-за этого у
/// области на втором экране и размер, и частота были чужими (#188).
fn sourceMonitorIndex() u32 {
    if (source.rectOf(chosenSource())) |a| {
        if (source.monitorOf(a)) |idx| return idx;
    } else |_| {}
    // Поперёк мониторов или окно исчезло — своего монитора у источника нет.
    return app.settings.monitor;
}

/// Частота обновления того экрана, с которого пишем.
///
/// Нужна не для красоты: захват отдаёт кадр тогда, когда рабочий стол его
/// показал. Просить больше кадров, чем экран показывает, можно — но взяться
/// им неоткуда, и в файле окажутся повторы. Человек должен узнать об этом
/// до записи, а не после.
fn screenRefresh() u32 {
    const list = source.listMonitors(app.allocator) catch return 0;
    defer app.allocator.free(list);
    for (list) |m| {
        if (m.index == sourceMonitorIndex()) return m.refresh_hz;
    }
    return if (list.len > 0) list[0].refresh_hz else 0;
}

/// Предупреждение, если просят больше кадров, чем экран умеет показать.
/// Пустая строка — значит всё в порядке.
fn fpsWarning(fps: u32, refresh_hz: u32, buf: []u8) []const u8 {
    if (refresh_hz == 0 or fps <= refresh_hz) return "";
    return lang.print(
        buf,
        " · экран обновляется {d} раз(а) в секунду: разных кадров будет {d}, остальные повторы",
        .{ refresh_hz, refresh_hz },
    ) catch "";
}

fn updateStatus() void {
    const p = app.rec.snapshot();
    var buf: [512]u8 = undefined;
    const secs = @as(f64, @floatFromInt(p.elapsed_ns)) / @as(f64, std.time.ns_per_s);
    // Что снимаем — пишем словами, а не только рисуем рамкой: рамка видна
    // на экране, а подпись читают, когда рамки уже не видно. Считает это
    // одно место на всех: окно, ответ серверу и пульт.
    var src_buf: [400]u8 = undefined;
    const source_text = sourceWords(&src_buf);

    const text = if (p.state == .idle) blk: {
        if (p.message_len > 0) {
            break :blk lang.print(&buf, "{s}\r\n{s} · источник: {s}", .{
                p.message_text(),
                hotkey_note,
                source_text,
            }) catch lang.t("готов");
        }
        var warn_buf: [160]u8 = undefined;
        break :blk lang.print(&buf, "готов · {s}, {s}\r\nисточник: {s}, {d} кадр/с{s}", .{
            hotkey_note,
            areaKeyNote(),
            source_text,
            app.settings.fps,
            fpsWarning(app.settings.fps, app.refresh_hz, &warn_buf),
        }) catch lang.t("готов");
    } else blk: {
        // В минимализме размер в строке состояния не пишется (#193).
        if (app.prefs.sizeVisible()) {
            break :blk lang.print(&buf, "{s}  {d:0>2}:{d:0>2}\r\nкадров {d}, потерь {d}, путь {s}, кадр {d}x{d}", .{
                p.state.label(),
                @as(u32, @intFromFloat(secs)) / 60,
                @as(u32, @intFromFloat(secs)) % 60,
                p.frames,
                p.dropped,
                p.backend.label(),
                p.area.width,
                p.area.height,
            }) catch lang.t("идёт запись");
        }
        break :blk lang.print(&buf, "{s}  {d:0>2}:{d:0>2}\r\nкадров {d}, потерь {d}, путь {s}", .{
            p.state.label(),
            @as(u32, @intFromFloat(secs)) / 60,
            @as(u32, @intFromFloat(secs)) % 60,
            p.frames,
            p.dropped,
            p.backend.label(),
        }) catch lang.t("идёт запись");
    };

    // Пока идёт проба или висит её итог — строка состояния про неё:
    // человек нажал кнопку и ждёт ответа именно там.
    var probe_buf: [160]u8 = undefined;
    const probe_text = app.probe.status(&probe_buf, win32.nowNs());
    setText(app.status, if (probe_text.len > 0) probe_text else text);
    setText(app.btn_pause, if (p.state == .paused) lang.t("Продолжить") else lang.t("Пауза"));
    // Источник могли сменить — кнопка должна называть то, что запишет.
    syncRecordLabel();
    updateTrayTip(p, secs);
    // Пульт показывает то же, что и окно: одно состояние, два места.
    remote_win.update(
        p.elapsed_ns,
        p.frames,
        p.dropped,
        // В минимализме размера нет нигде — и на пульте тоже (#193).
        if (app.prefs.sizeVisible()) p.area.width else 0,
        if (app.prefs.sizeVisible()) p.area.height else 0,
        p.state == .paused,
        if (app.sound_on) app.microphone.ring.level().peak else -1,
        // Круг «себя» на экране? По этому горит кнопка камеры на пульте.
        app.settings.camera and !app.web_off,
    );

    // Значки на кнопках зависят от состояния записи. Когда запись кончилась
    // сама, такт пульсации уже выключен, и без этой перерисовки на кнопке
    // остался бы квадрат «идёт запись».
    if (p.state != app.drawn_state) {
        app.drawn_state = p.state;
        for ([_]c.HWND{ app.btn_record, app.btn_area_rec, app.btn_pause }) |h| {
            _ = c.InvalidateRect(h, null, 0);
        }
    }

    // Имя файла на виду: человек должен знать, куда пишется, не открывая папку.
    var file_buf: [std.fs.max_path_bytes]u8 = undefined;
    if (p.state == .idle) {
        if (nextPath(&file_buf)) |path| {
            setText(app.lbl_file, std.fs.path.basename(path));
        } else |_| {}
    } else if (app.last_path_len > 0) {
        setText(app.lbl_file, std.fs.path.basename(app.last_path[0..app.last_path_len]));
    }

    // Кнопка вернулась в исходное, если запись кончилась сама.
    if (p.state == .idle) {
        setText(app.btn_record, recordLabel());
        _ = c.EnableWindow(app.btn_pause, 0);
    }
}

/// Кружок «себя» на экране во время записи.
///
/// Окно исключено из захвата, поэтому в файл оно не попадает — в файле
/// круг рисует движок. Здесь важно только одно: видеть лицо там, где оно
/// окажется в записи.
fn syncLiveBubble() void {
    if (!app.rec.isBusy() or !app.settings.camera or app.web_off) {
        live_bubble.hide();
        return;
    }
    if (app.self_buf == null) return;
    const view = app.rec.copySelfView(app.self_buf.?) orelse return;

    const area = app.rec_src;
    if (area.width == 0) return;
    const at = bubble.layout(area.width, area.height, app.settings.cam_size, app.settings.cam_margin, app.settings.cam_corner);
    var x = at.x;
    var y = at.y;
    if (app.settings.cam_fx >= 0 and app.settings.cam_fy >= 0) {
        x = @divTrunc(app.settings.cam_fx * @as(i32, @intCast(area.width)), 1000);
        y = @divTrunc(app.settings.cam_fy * @as(i32, @intCast(area.height)), 1000);
    }
    const d = bubble.diameterFor(area.width, area.height, app.settings.cam_size);
    const max_x = @max(@as(i32, @intCast(area.width)) - @as(i32, @intCast(d)), 0);
    const max_y = @max(@as(i32, @intCast(area.height)) - @as(i32, @intCast(d)), 0);
    x = std.math.clamp(x, 0, max_x);
    y = std.math.clamp(y, 0, max_y);
    live_bubble.show(area.x + x, area.y + y, d, .{ .border = app.settings.cam_border, .mirror = app.settings.cam_mirror });
    live_bubble.update(view.pixels, view.w, view.h, view.stride);
}

/// Кнопка «Записать» называет то, что запишет: экран, область или окно.
fn recordLabel() []const u8 {
    if (source.stillThere(app.window_handle)) return lang.t("Записать окно");
    if (app.area != null) return lang.t("Записать область");
    return lang.t("Записать экран");
}

var last_record_label: []const u8 = "";

/// Переписать подпись только когда она правда изменилась: `SetWindowText`
/// на каждой тике строки состояния — лишняя перерисовка кнопки.
fn syncRecordLabel() void {
    const text = recordLabel();
    if (std.mem.eql(u8, text, last_record_label)) return;
    last_record_label = text;
    setText(app.btn_record, text);
}

/// Размер рабочей части окна: ровно столько, сколько занимают органы
/// управления, плюс поле по краям. Считается от самой нижней и самой
/// правой кнопки — менять его надо, когда двигаются они.
const client_w: c_long = 524;
const client_h: c_long = 634;
/// WS_CLIPCHILDREN: окно не рисует там, где стоят его кнопки. Без этого
/// фон ложится поверх них, и они перерисовываются следом — а на окне,
/// которое обновляется по таймеру, это видно как мигание.
/// Окно тянется за край (просьба владельца 28.09.2026).
///
/// `WS_THICKFRAME` даёт рамку, за которую тянут, `WS_MAXIMIZEBOX` — кнопку
/// «во весь экран». Расставлено всё по-прежнему числами: тянется вширь
/// только то, чему ширина нужна, — поле звука, строка состояния и поле
/// броска. Остальное стоит на своих местах, как и стояло.
const main_style: c.DWORD = c.WS_OVERLAPPED | c.WS_CAPTION | c.WS_SYSMENU |
    c.WS_MINIMIZEBOX | c.WS_MAXIMIZEBOX | c.WS_THICKFRAME | c.WS_CLIPCHILDREN;

/// Ширина и высота, под которые расставлены числа в коде.
///
/// Меньше них окно не сжимается: подписи начали бы налезать друг на друга,
/// а это ровно то, за чем следит стенд `ui-smoke`.
pub const base_w: i32 = 524;
pub const base_h: i32 = 634;

/// Насколько окно шире своего обычного размера.
///
/// Одно число, а не «текущая ширина»: все числа в коде записаны для
/// обычного размера, и прибавка к ним читается прямо — «поле шире на
/// столько». Так меньше мест, где можно ошибиться на границу.
var grew_w: i32 = 0;
var grew_h: i32 = 0;

/// GWL_STYLE: признаки окна.
const gwl_style: c_int = -16;
/// Номер органа управления в его собственных полях.
const gwlp_id: c_int = -12;

/// Что вышло с раскладкой окна: сколько органов управления не поместилось
/// и насколько далеко уехал самый дальний.
///
/// Нужен стенду: «кнопка не влезла» — ошибка, которую видно только глазами
/// и только на той машине, где рамка окна оказалась толще ожидаемой.
/// Пусть её ловит машина.
pub const Layout = struct {
    client_w: i32 = 0,
    client_h: i32 = 0,
    controls: usize = 0,
    outside: usize = 0,
    /// Насколько самый дальний орган управления вышел за нижний край.
    over_bottom: i32 = 0,
    /// То же вправо.
    over_right: i32 = 0,
    /// Стоит ли у окна признак «не рисовать под своими кнопками».
    ///
    /// Без него фон окна ложится поверх кнопок, и они перерисовываются
    /// следом. На окне, которое обновляется по таймеру, это видно как
    /// мигание — и заметить это можно только глазами и только в движении.
    clips_children: bool = false,
    /// Сколько органов управления налезает друг на друга.
    ///
    /// Каждый может стоять внутри окна и нести целую подпись — и всё равно
    /// закрывать соседа. Так расширенная кнопка «Записать область» заехала
    /// на «Паузу»: подписи мерились, края окна проверялись, а взаимное
    /// расположение — нет.
    overlaps: usize = 0,
    /// Площадь худшего наложения и имена обоих виноватых.
    worst_overlap: i32 = 0,
    overlap_a: [96]u8 = @splat(0),
    overlap_a_len: usize = 0,
    overlap_b: [96]u8 = @splat(0),
    overlap_b_len: usize = 0,

    /// Сколько подписей не влезло в свой орган управления (#100).
    ///
    /// Орган управления может стоять на месте, а подпись в нём — быть
    /// обрезанной: положение этого не покажет. С одним языком подписи
    /// подгонялись глазами; со вторым языком глаз на всё не хватит — первый
    /// же перевод «Snap together» оказался на пятнадцать точек шире кнопки.
    cramped: usize = 0,
    /// Худшая из невлезших: сколько ей надо, сколько есть, и сам текст.
    cramped_need: i32 = 0,
    cramped_have: i32 = 0,
    cramped_text: [96]u8 = @splat(0),
    cramped_text_len: usize = 0,

    pub fn ok(self: Layout) bool {
        return self.outside == 0 and self.clips_children and self.cramped == 0;
    }

    pub fn overlapA(self: *const Layout) []const u8 {
        return self.overlap_a[0..self.overlap_a_len];
    }

    pub fn overlapB(self: *const Layout) []const u8 {
        return self.overlap_b[0..self.overlap_b_len];
    }

    pub fn crampedText(self: *const Layout) []const u8 {
        return self.cramped_text[0..self.cramped_text_len];
    }
};

/// Поля вокруг подписи, в точках. У простой кнопки — рамка с двух сторон;
/// у галочки и переключателя слева квадратик; кнопку, которую рисуем сами,
/// считаем с квадратным значком во всю её высоту.
/// Запас по краям подписи на кнопке.
///
/// Было восемь — и стенд уверял, что «Записать экран» и «Редактировать»
/// влезают, а на снимке окна они выходили с многоточием. Система добавляет
/// свои поля внутри кнопки, и восьми точек на них не хватает. Шестнадцать —
/// то, что сходится с тем, что видно глазами на снимке.
const caption_pad_button: i32 = 16;
const caption_pad_check: i32 = 20;

/// Сколько точек нужно подписи органа управления и сколько у него есть.
/// Пусто — мерить нечего: не кнопка и не надпись, подписи нет или она в
/// несколько строк (такие переносятся сами).
fn captionFit(child: c.HWND, style: isize, width: i32, height: i32, text_out: *[96]u8, text_len: *usize) ?DropFit {
    var class_buf: [32]u16 = undefined;
    const class_n: usize = @intCast(@max(c.GetClassNameW(child, @ptrCast(&class_buf), class_buf.len), 0));
    const is_button = std.mem.eql(u16, class_buf[0..class_n], wide("Button"));
    const is_static = std.mem.eql(u16, class_buf[0..class_n], wide("Static"));
    if (!is_button and !is_static) return null;

    var text_buf: [128]u16 = undefined;
    const n: usize = @intCast(@max(c.GetWindowTextW(child, @ptrCast(&text_buf), text_buf.len), 0));
    if (n == 0) return null;
    if (std.mem.indexOfScalar(u16, text_buf[0..n], '\n') != null) return null;
    // Надпись выше одной строки переносит слова сама.
    if (is_static and height > 26) return null;

    const dc = c.GetDC(child);
    if (dc == null) return null;
    defer _ = c.ReleaseDC(child, dc);
    const font_raw = c.SendMessageW(child, c.WM_GETFONT, 0, 0);
    const font: c.HGDIOBJ = if (font_raw != 0) @ptrFromInt(@as(usize, @intCast(font_raw))) else c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);
    var size: c.SIZE = std.mem.zeroes(c.SIZE);
    _ = c.GetTextExtentPoint32W(dc, @ptrCast(&text_buf), @intCast(n), &size);

    const kind = style & 0xF;
    const pad: i32 = if (is_static)
        0
    else if (kind == c.BS_OWNERDRAW)
        height + caption_pad_button
    else if (kind == c.BS_AUTOCHECKBOX or kind == c.BS_CHECKBOX or kind == c.BS_AUTORADIOBUTTON or kind == c.BS_RADIOBUTTON)
        caption_pad_check
    else
        caption_pad_button;

    text_len.* = std.unicode.utf16LeToUtf8(text_out, text_buf[0..@min(n, 30)]) catch 0;
    return .{ .need = size.cx + pad, .have = width };
}

/// Пройти по всем видимым органам управления и сверить с рабочей частью окна.
/// Мерить ли заодно поле звука.
///
/// Поле живёт только в главном окне. Первый заход сверял с ним ЛЮБОЕ
/// окно, и окно настроек оказалось «налезающим» одиннадцать раз подряд:
/// сравнивали его галочки с полем, которого у него нет.
pub const WithWave = enum { with_wave, no_wave };

pub fn measureLayout(hwnd: c.HWND) Layout {
    return measureLayoutOf(hwnd, .with_wave);
}

pub fn measureLayoutOf(hwnd: c.HWND, wave_too: WithWave) Layout {
    var out = Layout{};
    // Прямоугольники всех видимых детей: по ним ищем наложения.
    //
    // Нужно это оттого, что расширенная кнопка молча заехала на «Паузу», и
    // заметил это владелец, а не стенд: подписи мы мерили, а взаимное
    // расположение — нет. Пересечение видно только глазами и только у того,
    // кто откроет окно, — то есть это ровно тот случай, ради которого
    // стенды и заводятся.
    var boxes: [64]c.RECT = undefined;
    var names: [64][96]u8 = undefined;
    var name_lens: [64]usize = undefined;
    var count: usize = 0;
    var client: c.RECT = undefined;
    if (c.GetClientRect(hwnd, &client) == 0) return out;
    out.client_w = client.right;
    out.client_h = client.bottom;

    out.clips_children = c.GetWindowLongPtrW(hwnd, gwl_style) & c.WS_CLIPCHILDREN != 0;

    var child = c.GetWindow(hwnd, c.GW_CHILD);
    while (child != null) : (child = c.GetWindow(child, c.GW_HWNDNEXT)) {
        // Спрашиваем признак у самого органа управления, а не `IsWindowVisible`:
        // тот отвечает «нет» у всех детей, пока скрыто само окно, — а мерить
        // раскладку надо именно у скрытого.
        const style = c.GetWindowLongPtrW(child, gwl_style);
        if (style & c.WS_VISIBLE == 0) continue;
        var r: c.RECT = undefined;
        if (c.GetWindowRect(child, &r) == 0) continue;

        var top_left = c.POINT{ .x = r.left, .y = r.top };
        var bottom_right = c.POINT{ .x = r.right, .y = r.bottom };
        _ = c.ScreenToClient(hwnd, &top_left);
        _ = c.ScreenToClient(hwnd, &bottom_right);

        out.controls += 1;
        var cap_text: [96]u8 = undefined;
        var cap_len: usize = 0;
        if (count < boxes.len) {
            boxes[count] = .{
                .left = top_left.x,
                .top = top_left.y,
                .right = bottom_right.x,
                .bottom = bottom_right.y,
            };
            var raw: [128]u16 = undefined;
            const got = c.GetWindowTextW(child, &raw, raw.len);
            name_lens[count] = if (got > 0)
                std.unicode.utf16LeToUtf8(&names[count], raw[0..@intCast(got)]) catch 0
            else
                0;
            count += 1;
        }
        if (captionFit(child, style, r.right - r.left, r.bottom - r.top, &cap_text, &cap_len)) |fit| {
            if (fit.need > fit.have) {
                out.cramped += 1;
                if (fit.need - fit.have > out.cramped_need - out.cramped_have) {
                    out.cramped_need = fit.need;
                    out.cramped_have = fit.have;
                    out.cramped_text = cap_text;
                    out.cramped_text_len = cap_len;
                }
            }
        }
        const over_b = bottom_right.y - client.bottom;
        const over_r = bottom_right.x - client.right;
        if (over_b > 0 or over_r > 0 or top_left.x < 0 or top_left.y < 0) {
            out.outside += 1;
            out.over_bottom = @max(out.over_bottom, over_b);
            out.over_right = @max(out.over_right, over_r);
        }
    }

    // Поле осциллографа рисует само окно, а не отдельный орган управления,
    // поэтому сравнение «каждый с каждым» его не видит. А закрыть его
    // галочкой так же легко, как кнопкой кнопку, — и это уже случалось.
    const wave = if (wave_too == .with_wave) waveRect() else c.RECT{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
    for (0..count) |i| {
        if (wave_too == .no_wave) break;
        const a = boxes[i];
        const over_x = @min(a.right, wave.right) - @max(a.left, wave.left);
        const over_y = @min(a.bottom, wave.bottom) - @max(a.top, wave.top);
        if (over_x <= 0 or over_y <= 0) continue;
        out.overlaps += 1;
        const area = over_x * over_y;
        if (area <= out.worst_overlap) continue;
        out.worst_overlap = area;
        out.overlap_a = names[i];
        out.overlap_a_len = name_lens[i];
        const said = "поле волны";
        @memcpy(out.overlap_b[0..said.len], said);
        out.overlap_b_len = said.len;
    }

    // Наложения: сравниваем каждый с каждым. Детей меньше сотни, и это
    // делается один раз в стенде — считать хитрее незачем.
    for (0..count) |i| {
        for (i + 1..count) |j| {
            const a = boxes[i];
            const b = boxes[j];
            const over_x = @min(a.right, b.right) - @max(a.left, b.left);
            const over_y = @min(a.bottom, b.bottom) - @max(a.top, b.top);
            if (over_x <= 0 or over_y <= 0) continue;
            out.overlaps += 1;
            const area = over_x * over_y;
            if (area <= out.worst_overlap) continue;
            out.worst_overlap = area;
            out.overlap_a = names[i];
            out.overlap_a_len = name_lens[i];
            out.overlap_b = names[j];
            out.overlap_b_len = name_lens[j];
        }
    }
    return out;
}

/// Та же ловушка с выравниванием, что и в редакторе: `HDROP` приходит
/// числом, и превращать его в типизированный указатель Zig нельзя.
const dragQueryFileW = @extern(
    *const fn (usize, c.UINT, ?[*]u16, c.UINT) callconv(.winapi) c.UINT,
    .{ .name = "DragQueryFileW" },
);
const dragFinish = @extern(
    *const fn (usize) callconv(.winapi) void,
    .{ .name = "DragFinish" },
);

/// Как в итоге зарегистрировались горячие клавиши.
var hotkey_note: []const u8 = "";

/// Горячие клавиши. Сначала пробуем голые F9 и F10: их удобно нажимать вслепую.
/// Если заняты другой программой — а F9 занимают часто, — берём Ctrl+Alt+F9
/// и говорим об этом в окне. Молча остаться без горячих клавиш нельзя:
/// человек нажмёт и решит, что запись идёт.
fn registerHotkeys(hwnd: c.HWND) void {
    registerAreaHotkey(hwnd);
    // Шаблоны аннотаций: Ctrl+Alt+1..3. Не взялись — не беда, запись важнее.
    var i: c_int = 0;
    while (i < 3) : (i += 1) {
        _ = c.RegisterHotKey(hwnd, hotkey_template_base + i, c.MOD_CONTROL | c.MOD_ALT, '1' + @as(c_uint, @intCast(i)));
    }
    const mod_ctrl_alt: c.UINT = c.MOD_CONTROL | c.MOD_ALT;
    const plain_rec = c.RegisterHotKey(hwnd, hotkey_record, 0, c.VK_F9) != 0;
    const plain_pause = c.RegisterHotKey(hwnd, hotkey_pause, 0, c.VK_F10) != 0;
    if (plain_rec and plain_pause) {
        hotkey_note = lang.t("F9 — запись, F10 — пауза");
        return;
    }
    if (plain_rec) _ = c.UnregisterHotKey(hwnd, hotkey_record);
    if (plain_pause) _ = c.UnregisterHotKey(hwnd, hotkey_pause);

    const alt_rec = c.RegisterHotKey(hwnd, hotkey_record, mod_ctrl_alt, c.VK_F9) != 0;
    const alt_pause = c.RegisterHotKey(hwnd, hotkey_pause, mod_ctrl_alt, c.VK_F10) != 0;
    if (alt_rec and alt_pause) {
        hotkey_note = lang.t("F9 занята, работают Ctrl+Alt+F9 и Ctrl+Alt+F10");
        return;
    }
    hotkey_note = lang.t("горячие клавиши заняты, работают только кнопки");
}

/// Как зарегистрировалось сочетание «обвёл область и пишешь».
var area_key_note: [96]u8 = @splat(0);
var area_key_note_len: usize = 0;

fn areaKeyNote() []const u8 {
    return area_key_note[0..area_key_note_len];
}

fn sayAreaKey(text: []const u8) void {
    const n = @min(text.len, area_key_note.len);
    @memcpy(area_key_note[0..n], text[0..n]);
    area_key_note_len = n;
}

/// Зарегистрировать сочетание «обвёл область и пишешь».
///
/// Сочетание берём из настроек. Не вышло — говорим об этом словами:
/// молча остаться без клавиши нельзя, человек нажмёт и решит, что
/// запись идёт.
fn registerAreaHotkey(hwnd: c.HWND) void {
    _ = c.UnregisterHotKey(hwnd, hotkey_area);

    const text = app.prefs.areaKey();
    const keys = hotkey_mod.parse(text) catch |err| {
        var buf: [160]u8 = undefined;
        sayAreaKey(lang.print(&buf, "сочетание «{s}» не понято: {s}", .{
            text,
            hotkey_mod.explain(err),
        }) catch lang.t("сочетание не понято"));
        return;
    };

    if (c.RegisterHotKey(hwnd, hotkey_area, keys.modifiers(), keys.key) == 0) {
        var buf: [160]u8 = undefined;
        sayAreaKey(lang.print(&buf, "{s} занято другой программой", .{text}) catch lang.t("сочетание занято"));
        return;
    }
    var buf: [160]u8 = undefined;
    sayAreaKey(lang.print(&buf, "{s} — обвести область и писать", .{text}) catch "");
}

/// Одно нажатие — обвести область и начать запись. Второе — остановить
/// и спросить, как назвать файл.
///
/// Имя спрашиваем ПОСЛЕ записи, а не до: пока обводишь рамку, думать
/// об имени некогда, а после записи уже понятно, что получилось.
fn areaKeyPressed() void {
    if (app.rec.isBusy()) {
        const ask = app.started_by_area_key;
        stopRecording();
        if (ask) askNameForLast();
        return;
    }
    if (selectArea()) |r| {
        app.area = r;
        app.started_by_area_key = true;
        startRecording();
        // Окно могло быть свёрнуто: человек нажал сочетание, не глядя
        // на него, и должен увидеть, что запись пошла.
        updateStatus();
    }
}

/// Спросить имя для только что записанного файла и переименовать.
fn askNameForLast() void {
    app.started_by_area_key = false;
    if (app.last_path_len == 0) return;
    const current = app.last_path[0..app.last_path_len];

    var wide_path: [std.fs.max_path_bytes]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_path, current) catch return;
    wide_path[n] = 0;

    var chosen: [std.fs.max_path_bytes]u16 = undefined;
    @memcpy(chosen[0 .. n + 1], wide_path[0 .. n + 1]);

    var ofn = std.mem.zeroes(c.OPENFILENAMEW);
    ofn.lStructSize = @sizeOf(c.OPENFILENAMEW);
    ofn.hwndOwner = app.hwnd;
    ofn.lpstrFilter = lang.tw("Видео MP4\x00*.mp4\x00Все файлы\x00*.*\x00\x00");
    ofn.lpstrFile = &chosen;
    ofn.nMaxFile = chosen.len;
    ofn.lpstrTitle = lang.tw("Как назвать запись");
    ofn.lpstrDefExt = wide("mp4");
    ofn.Flags = c.OFN_OVERWRITEPROMPT | c.OFN_PATHMUSTEXIST;

    if (c.GetSaveFileNameW(&ofn) == 0) {
        // Отказались — файл остаётся под своим именем. Записанное
        // не пропадает оттого, что человек передумал его называть.
        setText(app.status, lang.t("запись сохранена под прежним именем"));
        return;
    }

    // Выбрали то же имя — переименовывать нечего.
    const same = std.mem.eql(u16, std.mem.sliceTo(&chosen, 0), wide_path[0..n]);
    if (same) return;

    if (c.MoveFileExW(@ptrCast(&wide_path), @ptrCast(&chosen), c.MOVEFILE_REPLACE_EXISTING) == 0) {
        setText(app.status, lang.t("переименовать не вышло: файл остался под прежним именем"));
        return;
    }

    // Запоминаем новое имя: по нему открывается «Открыть» и оно попадает
    // в недавние вместо старого.
    var utf8: [std.fs.max_path_bytes]u8 = undefined;
    const len = std.unicode.utf16LeToUtf8(&utf8, std.mem.sliceTo(&chosen, 0)) catch return;
    const keep = @min(len, app.last_path.len);
    @memcpy(app.last_path[0..keep], utf8[0..keep]);
    app.last_path_len = keep;

    // Старое имя попало в недавние при остановке — убираем его оттуда,
    // иначе в списке останется строка, ведущая в никуда.
    var i: usize = 0;
    while (i < app.recent.recorded.count) : (i += 1) {
        if (recent_mod.samePath(app.recent.recorded.at(i), current)) {
            app.recent.recorded.removeAt(i);
            break;
        }
    }
    rememberRecording();

    var note: [320]u8 = undefined;
    setText(app.status, lang.print(&note, "сохранено: {s}", .{
        std.fs.path.basename(app.last_path[0..app.last_path_len]),
    }) catch lang.t("сохранено"));
}

/// Подсказка значка в трее: состояние видно, даже когда окно свёрнуто
/// и человек работает на другом рабочем столе.
fn updateTrayTip(p: recorder.Progress, secs: f64) void {
    if (!app.tray_added) return;
    var text_buf: [128]u8 = undefined;
    const text = if (p.state == .idle)
        std.fmt.bufPrint(&text_buf, "Zig-Rec Studio — {s}", .{p.state.label()}) catch return
    else
        lang.print(&text_buf, "Zig-Rec Studio — {s} {d:0>2}:{d:0>2}, кадров {d}", .{
            p.state.label(),
            @as(u32, @intFromFloat(secs)) / 60,
            @as(u32, @intFromFloat(secs)) % 60,
            p.frames,
        }) catch return;
    if (std.mem.eql(u8, text, app.tray_tip[0..text.len])) return;
    @memcpy(app.tray_tip[0..text.len], text);

    var nid = std.mem.zeroes(c.NOTIFYICONDATAW);
    nid.cbSize = @sizeOf(c.NOTIFYICONDATAW);
    nid.hWnd = app.hwnd;
    nid.uID = 1;
    nid.uFlags = c.NIF_TIP;
    var wide_tip: [128]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_tip, text) catch return;
    @memcpy(nid.szTip[0..n], wide_tip[0..n]);
    nid.szTip[n] = 0;
    _ = c.Shell_NotifyIconW(c.NIM_MODIFY, &nid);
}

/// Нарисовать кнопку записи: значок слева, подпись справа.
///
/// Рисуем сами, потому что системная кнопка не умеет показывать состояние
/// значком, а подпись «Стоп» без красного квадрата читается медленнее.
fn drawRecordButton(item: *c.DRAWITEMSTRUCT) void {
    const dc = item.hDC;
    var rc = item.rcItem;

    // Рамка и фон — системные, чтобы кнопка выглядела как все кнопки Windows.
    var state: c.UINT = c.DFCS_BUTTONPUSH;
    if (item.itemState & c.ODS_SELECTED != 0) state |= c.DFCS_PUSHED;
    if (item.itemState & c.ODS_DISABLED != 0) state |= c.DFCS_INACTIVE;
    _ = c.DrawFrameControl(dc, &rc, c.DFC_BUTTON, state);

    const enabled = item.itemState & c.ODS_DISABLED == 0;
    const rec_state = app.rec.state();
    const id = item.CtlID;
    const look = if (id == id_pause)
        rec_dot.pauseLook(rec_state, enabled)
    else
        rec_dot.recordLook(rec_state, enabled, app.pulse);

    // У кнопки области значок шире: вокруг точки идёт пунктирная рамка,
    // та самая, что побежит вокруг выбранного прямоугольника при записи.
    const is_area = id == id_area_rec;
    const frame = rec_dot.areaFrame(look.radius);

    // Значок слева, по центру высоты.
    const cx = rc.left + @as(i32, if (is_area) 18 else 16);
    const cy = @divTrunc(rc.top + rc.bottom, 2);
    const r: i32 = @intCast(look.radius);
    const brush = c.CreateSolidBrush(look.color);
    defer _ = c.DeleteObject(brush);

    if (is_area) drawAreaFrame(dc, cx, cy, frame, look.color);
    if (is_area) drawFormatArrow(dc, rc, enabled);

    switch (look.shape) {
        .circle => {
            const old = c.SelectObject(dc, brush);
            const pen = c.CreatePen(c.PS_SOLID, 1, look.color);
            const old_pen = c.SelectObject(dc, pen);
            _ = c.Ellipse(dc, cx - r, cy - r, cx + r, cy + r);
            _ = c.SelectObject(dc, old_pen);
            _ = c.DeleteObject(pen);
            _ = c.SelectObject(dc, old);
        },
        .ring => {
            const pen = c.CreatePen(c.PS_SOLID, 2, look.color);
            const old_pen = c.SelectObject(dc, pen);
            const hollow = c.GetStockObject(c.HOLLOW_BRUSH);
            const old_brush = c.SelectObject(dc, hollow);
            _ = c.Ellipse(dc, cx - r, cy - r, cx + r, cy + r);
            _ = c.SelectObject(dc, old_brush);
            _ = c.SelectObject(dc, old_pen);
            _ = c.DeleteObject(pen);
        },
        .square => {
            var box = c.RECT{ .left = cx - r, .top = cy - r, .right = cx + r, .bottom = cy + r };
            _ = c.FillRect(dc, &box, brush);
        },
    }

    // Подпись справа от значка.
    var text: [256]u16 = undefined;
    const n = c.GetWindowTextW(item.hwndItem, &text, text.len);
    if (n > 0) {
        const text_left = rc.left + if (is_area) 22 + frame.half_w else @as(i32, 30);
        // У кнопки области справа живёт стрелка формата: подпись под неё
        // заезжать не должна, иначе они наложатся друг на друга.
        const text_right = rc.right - 6 - @as(i32, if (is_area) drop_w else 0);
        var text_rc = c.RECT{ .left = text_left, .top = rc.top, .right = text_right, .bottom = rc.bottom };
        _ = c.SetBkMode(dc, c.TRANSPARENT);
        _ = c.SetTextColor(dc, if (enabled) @as(c.COLORREF, 0x00202020) else @as(c.COLORREF, 0x00909090));
        const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
        const old_font = c.SelectObject(dc, font);
        _ = c.DrawTextW(dc, &text, n, &text_rc, c.DT_LEFT | c.DT_VCENTER | c.DT_SINGLELINE | c.DT_END_ELLIPSIS);
        _ = c.SelectObject(dc, old_font);
    }

    if (item.itemState & c.ODS_FOCUS != 0) {
        var focus_rc = c.RECT{ .left = rc.left + 3, .top = rc.top + 3, .right = rc.right - 3, .bottom = rc.bottom - 3 };
        _ = c.DrawFocusRect(dc, &focus_rc);
    }
}

/// Нарисовать кнопку выбора окна: рамка окна слева, подпись справа.
///
/// Значок рисуем сами, а не берём знак из шрифта: системный шрифт знает
/// не всякий знак, и вместо значка выходит пустой квадратик — на кнопках
/// пульта это уже случалось. Что и где рисовать, считает `rec_dot`,
/// и это проверено тестами; здесь только сама краска.
fn drawWindowButton(item: *c.DRAWITEMSTRUCT) void {
    const dc = item.hDC;
    var rc = item.rcItem;

    var state: c.UINT = c.DFCS_BUTTONPUSH;
    if (item.itemState & c.ODS_SELECTED != 0) state |= c.DFCS_PUSHED;
    if (item.itemState & c.ODS_DISABLED != 0) state |= c.DFCS_INACTIVE;
    _ = c.DrawFrameControl(dc, &rc, c.DFC_BUTTON, state);

    const enabled = item.itemState & c.ODS_DISABLED == 0;
    const chosen = chosenWindowName().len > 0;
    // Выбранное окно помечаем цветом значка: по кнопке видно, снимаем
    // окно или нет, не читая строку состояния.
    const ink: c.COLORREF = if (!enabled)
        rec_dot.grey
    else if (chosen)
        rec_dot.red
    else
        @as(c.COLORREF, 0x00505050);

    const g = rec_dot.windowGlyph(rc.bottom - rc.top);
    const cx = rc.left + 16;
    const cy = @divTrunc(rc.top + rc.bottom, 2);

    const pen = c.CreatePen(c.PS_SOLID, 1, ink);
    const old_pen = c.SelectObject(dc, pen);
    const hollow = c.GetStockObject(c.HOLLOW_BRUSH);
    const old_brush = c.SelectObject(dc, hollow);
    _ = c.Rectangle(dc, cx - g.half_w, cy - g.half_h, cx + g.half_w, cy + g.half_h);
    _ = c.SelectObject(dc, old_brush);

    // Полоса заголовка: сплошная, если окно выбрано, и одной чертой, если нет.
    const title_bottom = cy - g.half_h + g.title_h;
    if (chosen) {
        var bar = c.RECT{
            .left = cx - g.half_w + 1,
            .top = cy - g.half_h + 1,
            .right = cx + g.half_w - 1,
            .bottom = title_bottom,
        };
        const brush = c.CreateSolidBrush(ink);
        defer _ = c.DeleteObject(brush);
        _ = c.FillRect(dc, &bar, brush);
    } else {
        _ = c.MoveToEx(dc, cx - g.half_w, title_bottom, null);
        _ = c.LineTo(dc, cx + g.half_w, title_bottom);
        // Точка закрытия в правом углу заголовка.
        var dot = c.RECT{
            .left = cx + g.half_w - 1 - g.dot - 1,
            .top = cy - g.half_h + 2,
            .right = cx + g.half_w - 2,
            .bottom = cy - g.half_h + 2 + g.dot,
        };
        const brush = c.CreateSolidBrush(ink);
        defer _ = c.DeleteObject(brush);
        _ = c.FillRect(dc, &dot, brush);
    }
    _ = c.SelectObject(dc, old_pen);
    _ = c.DeleteObject(pen);

    var text: [256]u16 = undefined;
    const n = c.GetWindowTextW(item.hwndItem, &text, text.len);
    if (n > 0) {
        var text_rc = c.RECT{
            .left = cx + g.half_w + 8,
            .top = rc.top,
            .right = rc.right - 6,
            .bottom = rc.bottom,
        };
        _ = c.SetBkMode(dc, c.TRANSPARENT);
        _ = c.SetTextColor(dc, if (enabled) @as(c.COLORREF, 0x00202020) else @as(c.COLORREF, 0x00909090));
        const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
        const old_font = c.SelectObject(dc, font);
        _ = c.DrawTextW(dc, &text, n, &text_rc, c.DT_LEFT | c.DT_VCENTER | c.DT_SINGLELINE | c.DT_END_ELLIPSIS);
        _ = c.SelectObject(dc, old_font);
    }

    if (item.itemState & c.ODS_FOCUS != 0) {
        var focus_rc = c.RECT{ .left = rc.left + 3, .top = rc.top + 3, .right = rc.right - 3, .bottom = rc.bottom - 3 };
        _ = c.DrawFocusRect(dc, &focus_rc);
    }
}

/// Пунктирная рамка вокруг значка записи.
///
/// Рисуем штрихами вручную, а не пунктирным пером: перо Windows кладёт
/// точки по своему шагу, и на короткой стороне их выходит две с половиной.
/// Свой шаг даёт одинаковый пунктир на всех четырёх сторонах — тот же,
/// что у рамки вокруг записываемой области.
/// Поле со стрелкой в правой части кнопки «Записать область».
///
/// Рисуем сами, а не берём кнопку с BS_SPLITBUTTON: эта кнопка и так своя
/// (BS_OWNERDRAW) — у неё пунктирная рамка вокруг точки, которой у системной
/// кнопки быть не может. Черта отделяет «нажать и писать» от «выбрать
/// формат»: без неё человек не догадается, что справа другое действие.
fn drawFormatArrow(dc: c.HDC, rc: c.RECT, enabled: bool) void {
    const x0 = rc.right - drop_w;
    const ink: c.COLORREF = if (enabled) 0x00404040 else 0x00A0A0A0;

    const pen = c.CreatePen(c.PS_SOLID, 1, if (enabled) @as(c.COLORREF, 0x00C0C0C0) else @as(c.COLORREF, 0x00E0E0E0));
    const old_pen = c.SelectObject(dc, pen);
    _ = c.MoveToEx(dc, x0, rc.top + 5, null);
    _ = c.LineTo(dc, x0, rc.bottom - 5);
    _ = c.SelectObject(dc, old_pen);
    _ = c.DeleteObject(pen);

    // Треугольник вниз: три горизонтальные чёрточки, каждая короче верхней.
    // Так он выходит ровным на любом увеличении шрифта, в отличие от знака
    // «▾» из системного шрифта, которого на чужой машине может не быть.
    const cx = x0 + @divTrunc(drop_w, 2);
    const cy = @divTrunc(rc.top + rc.bottom, 2) + 1;
    const brush = c.CreateSolidBrush(ink);
    defer _ = c.DeleteObject(@ptrCast(brush));
    var i: i32 = 0;
    while (i < 4) : (i += 1) {
        var bar = c.RECT{ .left = cx - 4 + i, .top = cy - 2 + i, .right = cx + 4 - i, .bottom = cy - 1 + i };
        _ = c.FillRect(dc, &bar, brush);
    }
}

fn drawAreaFrame(dc: c.HDC, cx: i32, cy: i32, frame: rec_dot.AreaFrame, color: c.COLORREF) void {
    const brush = c.CreateSolidBrush(color);
    defer _ = c.DeleteObject(@ptrCast(brush));

    const left = cx - frame.half_w;
    const right = cx + frame.half_w;
    const top = cy - frame.half_h;
    const bottom = cy + frame.half_h;
    const step = frame.dash * 2;

    var x = left;
    while (x < right) : (x += step) {
        const end = @min(x + frame.dash, right);
        var up = c.RECT{ .left = x, .top = top, .right = end, .bottom = top + 1 };
        _ = c.FillRect(dc, &up, brush);
        var down = c.RECT{ .left = x, .top = bottom, .right = end, .bottom = bottom + 1 };
        _ = c.FillRect(dc, &down, brush);
    }

    var y = top;
    while (y < bottom) : (y += step) {
        const end = @min(y + frame.dash, bottom);
        var l = c.RECT{ .left = left, .top = y, .right = left + 1, .bottom = end };
        _ = c.FillRect(dc, &l, brush);
        var r = c.RECT{ .left = right, .top = y, .right = right + 1, .bottom = end };
        _ = c.FillRect(dc, &r, brush);
    }
}

/// Место осциллографа в окне.
/// То же поле, но наружу: стенд снимка ищет волну ровно в нём, а не по
/// всему окну. Один источник на рисование и на проверку — иначе они
/// разъедутся, и стенд будет смотреть не туда.
pub fn waveArea() c.RECT {
    return waveRect();
}

fn waveRect() c.RECT {
    // Поле начинается НИЖЕ ряда галочек (они на 232..256).
    //
    // Раньше оно начиналось с 228 и уходило под них: галочки «Курсор и
    // клики», «Звук из колонок» и «врозь» переехали в этот ряд позже, и
    // осциллограф оказался наполовину закрыт. На снимке окна это читалось
    // как «микрофон рисует прямую линию» — видна была только верхняя
    // кромка волны, торчащая из-под галочек.
    // Вширь и вниз поле растёт вместе с окном: осциллограмме и
    // спектрограмме место нужнее всего — на них и смотрят.
    return .{ .left = 112, .top = 262, .right = 510 + grew_w, .bottom = 322 + grew_h };
}

/// Рисуем осциллограф не прямо на экране, а в памяти, и переносим готовым.
///
/// Иначе на каждом такте видно, как поле сначала заливается тёмным, а потом
/// по нему бежит линия. Двенадцать раз в секунду это читается как дрожание
/// панели, хотя на самом деле картинка не меняется.
fn paintWaveBuffered(hwnd: c.HWND, dc: c.HDC) void {
    const box = waveRect();
    const w = box.right - box.left;
    const h = box.bottom - box.top;

    const mem = c.CreateCompatibleDC(dc);
    if (mem == null) return drawWave(hwnd, dc);
    defer _ = c.DeleteDC(mem);

    const bmp = c.CreateCompatibleBitmap(dc, w, h);
    if (bmp == null) return drawWave(hwnd, dc);
    defer _ = c.DeleteObject(@ptrCast(bmp));

    const old_bmp = c.SelectObject(mem, @ptrCast(bmp));
    defer _ = c.SelectObject(mem, old_bmp);

    // Начало координат сдвигаем: `drawWave` считает в координатах окна,
    // и переучивать её ради буфера значило бы вести две системы координат.
    _ = c.SetViewportOrgEx(mem, -box.left, -box.top, null);
    drawWave(hwnd, mem);
    _ = c.SetViewportOrgEx(mem, 0, 0, null);

    _ = c.BitBlt(dc, box.left, box.top, w, h, mem, 0, 0, c.SRCCOPY);
}

/// Где горит лампочка сервера.
/// Всё, что уголку нужно знать о сервере.
fn cornerFacts() corner.Facts {
    return .{
        .state = app.server.state(),
        .address = app.prefs.listenAddress(),
        .reach = app.reach[0..app.reach_len],
        .port = app.prefs.port,
        .running = app.server.isRunning(),
        .served = app.server.served.load(.monotonic),
        .why = if (app.server.failure) |err| errors.short(err) else "",
    };
}

fn serverLampRect() c.RECT {
    // Ряд сервера начинается от левого края: слева от него ничего нет,
    // а надписи с адресом интерфейса и числом просьб нужна вся ширина (#86).
    // Лампочка едет вниз вместе со своим рядом: она рисуется, а не
    // переставляется как орган управления, и на растянутом окне осталась
    // висеть посреди поля звука — одна, без своей надписи.
    return .{ .left = 14, .top = 438 + grew_h, .right = 28, .bottom = 452 + grew_h };
}

fn drawServerLamp(dc: c.HDC) void {
    var text_buf: [96]u8 = undefined;
    const box = serverLampRect();
    const color = corner.look(&text_buf, cornerFacts()).dot;

    const brush = c.CreateSolidBrush(color);
    defer _ = c.DeleteObject(@ptrCast(brush));
    const pen = c.CreatePen(c.PS_SOLID, 1, 0x00707070);
    defer _ = c.DeleteObject(@ptrCast(pen));

    const old_brush = c.SelectObject(dc, @ptrCast(brush));
    defer _ = c.SelectObject(dc, old_brush);
    const old_pen = c.SelectObject(dc, @ptrCast(pen));
    defer _ = c.SelectObject(dc, old_pen);

    _ = c.Ellipse(dc, box.left, box.top, box.right, box.bottom);
}

/// Поле, куда бросают файл.
///
/// Пунктир, а не сплошная рамка: сплошная читается как кнопка, а сюда
/// не нажимают. Пунктирную рамку с подписью посередине понимают без слов —
/// так выглядит место для броска везде.
fn drawDropZone(dc: c.HDC) void {
    const box = dropZone();
    const pen = c.CreatePen(c.PS_DOT, 1, 0x00A0A0A0);
    defer _ = c.DeleteObject(@ptrCast(pen));
    const old_pen = c.SelectObject(dc, @ptrCast(pen));
    defer _ = c.SelectObject(dc, old_pen);
    const hollow = c.GetStockObject(c.NULL_BRUSH);
    const old_brush = c.SelectObject(dc, hollow);
    defer _ = c.SelectObject(dc, old_brush);
    _ = c.Rectangle(dc, box.left, box.top, box.right, box.bottom);

    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);
    _ = c.SetBkMode(dc, c.TRANSPARENT);
    _ = c.SetTextColor(dc, 0x00808080);

    var rect = box;
    var wide_buf: [128]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, lang.t(drop_text)) catch return;
    _ = c.DrawTextW(
        dc,
        @ptrCast(&wide_buf),
        @intCast(n),
        &rect,
        c.DT_CENTER | c.DT_VCENTER | c.DT_SINGLELINE,
    );
}

/// Шрифт с подчёркиванием — для надписи, по которой можно щёлкнуть.
///
/// Создаётся один раз и живёт до конца: пересоздавать шрифт на каждое
/// обновление уголка значило бы течь ресурсами Windows раз в секунду.
var link_font: ?*anyopaque = null;

fn linkFont() ?*anyopaque {
    if (link_font) |f| return f;
    var lf: c.LOGFONTW = undefined;
    const base = c.GetStockObject(c.DEFAULT_GUI_FONT);
    if (c.GetObjectW(base, @sizeOf(c.LOGFONTW), &lf) == 0) return null;
    lf.lfUnderline = 1;
    link_font = @ptrCast(c.CreateFontIndirectW(&lf));
    return link_font;
}

fn refreshServerRow(hwnd: c.HWND) void {
    var corner_text: [96]u8 = undefined;
    setText(app.lbl_server, corner.look(&corner_text, cornerFacts()).text);
    // Надпись-ссылка подчёркнута, обычная — нет. Иначе о том, что по ней
    // можно щёлкнуть, никто не догадается, а подчёркнутое «MCP off»
    // обещало бы то, чего нет.
    const clickable = corner.addressClickable(cornerFacts());
    const font: ?*anyopaque = if (clickable) linkFont() else @ptrCast(c.GetStockObject(c.DEFAULT_GUI_FONT));
    if (font) |f| _ = c.SendMessageW(app.lbl_server, c.WM_SETFONT, @intFromPtr(f), 1);
    _ = c.InvalidateRect(app.lbl_server, null, 1);
    var corner_button: [96]u8 = undefined;
    setText(app.btn_server, corner.look(&corner_button, cornerFacts()).button);
    var lamp = serverLampRect();
    _ = c.InvalidateRect(hwnd, &lamp, 0);
}

/// Создать папку, если её нет. Ошибку не возвращаем: папка может уже быть,
/// и это не повод беспокоить человека.
fn ensureDir(path: []const u8) void {
    if (path.len == 0) return;
    var wide_buf: [std.fs.max_path_bytes]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, path) catch return;
    wide_buf[n] = 0;
    _ = c.CreateDirectoryW(@ptrCast(&wide_buf), null);
}

/// Поля окна настроек: пока оно открыто, здесь лежат его элементы.
const SettingsWindow = struct {
    hwnd: c.HWND = null,
    dir_box: c.HWND = null,
    template_box: c.HWND = null,
    port_box: c.HWND = null,
    serve_box: c.HWND = null,
    tray_box: c.HWND = null,
    portable_box: c.HWND = null,
    home_label: c.HWND = null,
    area_key_box: c.HWND = null,
    listen_box: c.HWND = null,
    boost_box: c.HWND = null,
    follow_box: c.HWND = null,
    motion_box: c.HWND = null,
    lang_ru_box: c.HWND = null,
    lang_en_box: c.HWND = null,
    minimal_box: c.HWND = null,
    detailed_box: c.HWND = null,
    /// Нажали «Сохранить», а не «Отмена».
    accepted: bool = false,
};

var settings_win: SettingsWindow = .{};

/// Место под путь к своему хозяйству. Отдельно от `app`, потому что
/// переживает смену способа хранения прямо во время работы.
var home_store: [paths.max_path]u8 = @splat(0);

pub fn editBox(parent: c.HWND, id: c_int, x: i32, y: i32, w: i32, h: i32) c.HWND {
    const hwnd = c.CreateWindowExW(
        c.WS_EX_CLIENTEDGE,
        wide("EDIT"),
        wide(""),
        c.WS_CHILD | c.WS_VISIBLE | c.WS_TABSTOP | c.ES_AUTOHSCROLL,
        x,
        y,
        w,
        h,
        parent,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    );
    _ = c.SetWindowLongPtrW(hwnd, c.GWLP_ID, id);
    applyFont(hwnd);
    return hwnd;
}

pub fn boxText(hwnd: c.HWND, buf: []u8) []const u8 {
    var wide_buf: [512]u16 = undefined;
    const n = c.GetWindowTextW(hwnd, &wide_buf, wide_buf.len);
    if (n <= 0) return "";
    const len = std.unicode.utf16LeToUtf8(buf, wide_buf[0..@intCast(n)]) catch return "";
    return buf[0..len];
}

fn settingsProc(hwnd: c.HWND, msg: c.UINT, wp: c.WPARAM, lp: c.LPARAM) callconv(.winapi) c.LRESULT {
    switch (msg) {
        c.WM_COMMAND => {
            switch (wp & 0xFFFF) {
                id_set_browse => browseForDir(hwnd),
                id_set_pick => showListenPicker(hwnd),
                id_set_ok => {
                    settings_win.accepted = true;
                    _ = c.DestroyWindow(hwnd);
                },
                id_set_cancel => _ = c.DestroyWindow(hwnd),
                else => {},
            }
            return 0;
        },
        c.WM_CLOSE => {
            _ = c.DestroyWindow(hwnd);
            return 0;
        },
        c.WM_DESTROY => {
            // Снимаем поля до того, как окно исчезнет: после этого читать
            // из них уже нечего.
            if (settings_win.accepted) collectSettings();
            settings_win.hwnd = null;
            return 0;
        },
        else => {},
    }
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

/// Забрать введённое в настройки.
fn collectSettings() void {
    var buf: [512]u8 = undefined;

    const dir_text = boxText(settings_win.dir_box, &buf);
    if (dir_text.len > 0) app.prefs.setDir(dir_text);

    var buf2: [512]u8 = undefined;
    app.prefs.setTemplate(boxText(settings_win.template_box, &buf2));

    var buf3: [64]u8 = undefined;
    // Негодный порт не берём и прежний не портим: правило живёт в настройках
    // и проверено тестами.
    _ = app.prefs.setPort(boxText(settings_win.port_box, &buf3));

    var addr_buf: [128]u8 = undefined;
    const addr_text = boxText(settings_win.listen_box, &addr_buf);
    var addr_note: [256]u8 = undefined;
    if (!app.prefs.setListenAddress(addr_text)) {
        setText(app.status, listen.rejected(&addr_note, addr_text));
    } else {
        // Про открытый наружу порт говорим прямо и сразу: человек должен
        // узнать об этом здесь, а не потом и от кого-то другого. Слова —
        // в `listen`, одни на окно и стенд.
        const warn = listen.warning(&addr_note, app.prefs.listenAddress());
        if (warn.len > 0) setText(app.status, warn);
    }

    var key_buf: [128]u8 = undefined;
    const key_text = boxText(settings_win.area_key_box, &key_buf);
    if (!app.prefs.setAreaKey(key_text)) {
        // Негодное сочетание не берём и прежнее не портим: причину
        // называем словами, иначе человек не поймёт, почему не вышло.
        const why = if (hotkey_mod.parse(key_text)) |_| "" else |err| hotkey_mod.explain(err);
        var note: [256]u8 = undefined;
        setText(app.status, lang.print(&note, "сочетание не принято: {s}", .{why}) catch lang.t("сочетание не принято"));
    }

    app.prefs.serve_at_start = c.SendMessageW(settings_win.serve_box, c.BM_GETCHECK, 0, 0) != 0;
    app.prefs.keep_in_tray = c.SendMessageW(settings_win.tray_box, c.BM_GETCHECK, 0, 0) != 0;
    app.prefs.boost_off = c.SendMessageW(settings_win.boost_box, c.BM_GETCHECK, 0, 0) == 0;
    app.prefs.follow_cursor = c.SendMessageW(settings_win.follow_box, c.BM_GETCHECK, 0, 0) != 0;
    const motion_before = app.prefs.motion_wave;
    app.prefs.motion_wave = c.SendMessageW(settings_win.motion_box, c.BM_GETCHECK, 0, 0) != 0;
    const lang_before = app.prefs.language;
    app.prefs.language = if (c.SendMessageW(settings_win.lang_en_box, c.BM_GETCHECK, 0, 0) != 0) .en else .ru;
    // Режим показа размера (#193): спрашиваем минимализм, подробный —
    // это «не выбран минимализм».
    app.prefs.minimal_off = c.SendMessageW(settings_win.minimal_box, c.BM_GETCHECK, 0, 0) != 0;

    // Сначала способ хранения: от него зависит, куда лягут настройки.
    const want: paths.Mode = if (c.SendMessageW(settings_win.portable_box, c.BM_GETCHECK, 0, 0) != 0)
        .portable
    else
        .classic;
    if (want != paths.currentMode()) {
        if (paths.setMode(want)) {
            var home_buf: [paths.max_path]u8 = undefined;
            if (paths.base(&home_buf)) |dir| {
                const n = @min(dir.len, home_store.len);
                @memcpy(home_store[0..n], dir[0..n]);
                app.home = home_store[0..n];
            } else |_| {}
        } else {
            setText(app.status, lang.t("способ хранения не сменился: папка программы недоступна"));
        }
    }

    if (!settings_mod.save(&app.prefs, app.home)) {
        setText(app.status, lang.t("настройки не сохранились: папка недоступна"));
        return;
    }
    // Новая папка может ещё не существовать — создаём, иначе первая же
    // запись упадёт на ровном месте.
    ensureDir(app.prefs.dir());
    // Сочетание могло смениться — перерегистрируем прямо сейчас,
    // а не при следующем запуске.
    registerAreaHotkey(app.hwnd);
    // Волна движения включилась или выключилась — открытый редактор должен
    // узнать об этом сейчас, а не при следующем открытии (#134).
    if (app.prefs.motion_wave != motion_before) announceMotion(app.prefs.motion_wave);
    // Язык — сразу, на месте: окна не пересоздаются (#100).
    if (app.prefs.language != lang_before) applyLanguage(app.prefs.language);
    setText(app.status, lang.t("настройки сохранены"));
}

/// Выбрать папку записей.
///
/// Системный выбор папки, а не ввод пути руками: путь с опечаткой
/// обнаруживается только в момент записи, когда уже поздно.
fn browseForDir(hwnd: c.HWND) void {
    var display: [std.fs.max_path_bytes]u16 = undefined;
    var info = std.mem.zeroes(c.BROWSEINFOW);
    info.hwndOwner = hwnd;
    info.pszDisplayName = &display;
    info.lpszTitle = lang.tw("Куда класть записи");
    info.ulFlags = c.BIF_RETURNONLYFSDIRS | c.BIF_NEWDIALOGSTYLE;

    const list = c.SHBrowseForFolderW(&info);
    if (list == null) return;

    var path: [std.fs.max_path_bytes]u16 = undefined;
    if (c.SHGetPathFromIDListW(list, &path) == 0) return;

    var utf8: [std.fs.max_path_bytes]u8 = undefined;
    const len = std.unicode.utf16LeToUtf8(&utf8, std.mem.sliceTo(&path, 0)) catch return;
    var wide_buf: [std.fs.max_path_bytes]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, utf8[0..len]) catch return;
    wide_buf[n] = 0;
    _ = c.SetWindowTextW(settings_win.dir_box, @ptrCast(&wide_buf));
}

/// Окно настроек.
/// На каком поле открыть настройки.
const SettingsFocus = enum { none, listen };

fn showSettings(owner: c.HWND) void {
    showSettingsAt(owner, .none);
}

/// Открыть настройки и сразу встать в поле, ради которого их открыли.
///
/// Со щелчка по адресу человек идёт менять адрес — и должен оказаться
/// в нём, с выделенным содержимым, а не искать поле глазами.
fn showSettingsAt(owner: c.HWND, focus: SettingsFocus) void {
    if (settings_win.hwnd != null) {
        _ = c.SetForegroundWindow(settings_win.hwnd);
        focusSettingsField(focus);
        return;
    }
    createSettings(owner);
    focusSettingsField(focus);
}

fn focusSettingsField(focus: SettingsFocus) void {
    const box = switch (focus) {
        .none => return,
        .listen => settings_win.listen_box,
    };
    if (box == null) return;
    _ = c.SetFocus(box);
    // Всё содержимое выделено: адрес чаще меняют целиком, чем правят
    // в середине.
    _ = c.SendMessageW(box, c.EM_SETSEL, 0, -1);
}

fn createSettings(owner: c.HWND) void {
    const hinst: c.HINSTANCE = @ptrCast(c.GetModuleHandleW(null));
    var wc = std.mem.zeroes(c.WNDCLASSEXW);
    wc.cbSize = @sizeOf(c.WNDCLASSEXW);
    wc.lpfnWndProc = settingsProc;
    wc.hInstance = hinst;
    wc.lpszClassName = wide("ZigRecSettings");
    wc.hbrBackground = @ptrFromInt(@as(usize, c.COLOR_BTNFACE) + 1);
    setSystemCursor(&wc.hCursor, idc_arrow);
    setAppIcon(&wc.hIcon);
    _ = c.RegisterClassExW(&wc);

    const hwnd = c.CreateWindowExW(
        c.WS_EX_DLGMODALFRAME,
        wide("ZigRecSettings"),
        lang.tw("Настройки"),
        // WS_CLIPCHILDREN и здесь: фон окна не ложится поверх галочек.
        // Настройки не перерисовываются по таймеру, и мигания не было бы,
        // но правило одно на все окна — так его проще держать.
        c.WS_OVERLAPPED | c.WS_CAPTION | c.WS_SYSMENU | c.WS_CLIPCHILDREN,
        c.CW_USEDEFAULT,
        c.CW_USEDEFAULT,
        520,
        556,
        owner,
        null,
        hinst,
        null,
    ) orelse return;

    settings_win = .{ .hwnd = hwnd };

    _ = label(hwnd, settings_labels[0].text, 14, 16, settings_labels[0].width, 20);
    settings_win.dir_box = editBox(hwnd, id_set_dir, 14, 38, 380, 24);
    _ = button(hwnd, "Обзор…", id_set_browse, 402, 37, 90, 26, 0);

    _ = label(hwnd, settings_labels[1].text, 14, 74, settings_labels[1].width, 20);
    settings_win.template_box = editBox(hwnd, id_set_template, 14, 96, 300, 24);

    _ = label(hwnd, settings_labels[2].text, 14, 134, settings_labels[2].width, 20);
    settings_win.area_key_box = editBox(hwnd, id_set_area_key, 218, 132, 150, 24);

    _ = label(hwnd, settings_labels[3].text, 14, 168, settings_labels[3].width, 20);
    settings_win.listen_box = editBox(hwnd, id_set_listen, 218, 166, 120, 24);
    // «…» рядом с полем: список адресов машины, откуда выбрать (#86).
    _ = button(hwnd, "…", id_set_pick, 342, 165, 26, 26, 0);
    settings_win.port_box = editBox(hwnd, id_set_port, 376, 166, 90, 24);

    settings_win.serve_box = button(hwnd, "Поднимать сервер при запуске", id_set_serve, 14, 200, 300, 24, c.BS_AUTOCHECKBOX);
    settings_win.tray_box = button(hwnd, "Оставаться в трее при закрытии окна", id_set_tray, 14, 228, 380, 24, c.BS_AUTOCHECKBOX);

    settings_win.boost_box = button(
        hwnd,
        "Разгон: включить все ускорения (ultra-speed)",
        id_set_boost,
        14,
        256,
        380,
        24,
        c.BS_AUTOCHECKBOX,
    );

    settings_win.portable_box = button(
        hwnd,
        "Portable: хранить своё рядом с программой",
        id_set_portable,
        14,
        284,
        360,
        24,
        c.BS_AUTOCHECKBOX,
    );
    // Прямо говорим, где программа оставляет следы: это её решение,
    // но знать о нём должен владелец машины.
    settings_win.follow_box = button(hwnd, "Область записи едет за курсором", id_set_follow, 14, 312, 380, 24, c.BS_AUTOCHECKBOX);
    // Волна движения (#134). Подпись говорит и о цене: считать её — значит
    // раскодировать все кадры, и на длинной записи это минуты.
    settings_win.motion_box = button(hwnd, "Волна движения на видеодорожке (считается при открытии)", id_set_motion, 14, 340, 480, 24, c.BS_AUTOCHECKBOX);
    // Язык (#100). Подпись понятна на обоих языках: искать её будет как раз
    // тот, кто не читает на текущем.
    _ = label(hwnd, "Язык (Language)", 14, 372, 200, 20);
    settings_win.lang_ru_box = button(hwnd, "Ru", id_set_lang_ru, 218, 370, 60, 24, c.BS_AUTORADIOBUTTON | c.WS_GROUP);
    settings_win.lang_en_box = button(hwnd, "En", id_set_lang_en, 282, 370, 60, 24, c.BS_AUTORADIOBUTTON);
    // Режим показа размера кадра (#193). В подробном разрешение пишется на
    // пульте, у курсора при обводе и в строке состояния; в минимализме —
    // нигде. Подписи короткие: место в окне считано по буквам.
    _ = label(hwnd, "Размер кадра (Detail)", 14, 402, 200, 20);
    settings_win.detailed_box = button(hwnd, "Подробный", id_set_detailed, 218, 400, 110, 24, c.BS_AUTORADIOBUTTON | c.WS_GROUP);
    settings_win.minimal_box = button(hwnd, "Минимализм", id_set_minimal, 334, 400, 110, 24, c.BS_AUTORADIOBUTTON);
    // Подпись «где лежат данные» едет вниз вместе со своим рядом, и она
    // уже, чем была: при ширине 490 она вылезала за правый край окна на
    // шесть точек — стенд окна настроек нашёл это первым же запуском,
    // а глазами этого никто не видел. И ещё она налезала на кнопки
    // «Отмена» и «Сохранить»: это тоже было и раньше.
    settings_win.home_label = label(hwnd, "", 14, 430, 380, 20);

    _ = button(hwnd, "Сохранить", id_set_ok, 300, 462, 100, 30, 0);
    _ = button(hwnd, "Отмена", id_set_cancel, 408, 434, 90, 30, 0);

    // Показываем то, что есть сейчас.
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const current_dir = if (app.prefs.dir().len > 0) app.prefs.dir() else app.out_dir;
    const shown = std.fmt.bufPrint(&buf, "{s}", .{current_dir}) catch app.out_dir;
    setText(settings_win.dir_box, shown);
    setText(settings_win.template_box, app.prefs.nameTemplate());

    var port_buf: [16]u8 = undefined;
    setText(settings_win.port_box, std.fmt.bufPrint(&port_buf, "{d}", .{app.prefs.port}) catch "15599");
    setText(settings_win.area_key_box, app.prefs.areaKey());
    setText(settings_win.listen_box, app.prefs.listenAddress());
    _ = c.SendMessageW(settings_win.serve_box, c.BM_SETCHECK, if (app.prefs.serve_at_start) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.tray_box, c.BM_SETCHECK, if (app.prefs.keep_in_tray) 1 else 0, 0);

    const mode = paths.currentMode();
    _ = c.SendMessageW(settings_win.portable_box, c.BM_SETCHECK, if (mode == .portable) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.motion_box, c.BM_SETCHECK, if (app.prefs.motion_wave) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.boost_box, c.BM_SETCHECK, if (app.prefs.boost()) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.follow_box, c.BM_SETCHECK, if (app.prefs.follow_cursor) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.lang_ru_box, c.BM_SETCHECK, if (app.prefs.language == .ru) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.lang_en_box, c.BM_SETCHECK, if (app.prefs.language == .en) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.detailed_box, c.BM_SETCHECK, if (app.prefs.sizeVisible()) 1 else 0, 0);
    _ = c.SendMessageW(settings_win.minimal_box, c.BM_SETCHECK, if (app.prefs.sizeVisible()) 0 else 1, 0);
    var home_text: [640]u8 = undefined;
    setText(settings_win.home_label, lang.print(&home_text, "Своё лежит в: {s}", .{app.home}) catch app.home);

    for ([_]c.HWND{
        settings_win.dir_box,
        settings_win.template_box,
        settings_win.port_box,
        settings_win.serve_box,
        settings_win.tray_box,
        settings_win.area_key_box,
        settings_win.listen_box,
        settings_win.boost_box,
        settings_win.follow_box,
    }) |h| applyFont(h);
    var child = c.GetWindow(hwnd, c.GW_CHILD);
    while (child != null) : (child = c.GetWindow(child, c.GW_HWNDNEXT)) applyFont(child);

    _ = c.ShowWindow(hwnd, c.SW_SHOW);
    _ = c.UpdateWindow(hwnd);
}

/// Полоса меню.
///
/// Меню, а не ещё один ряд кнопок: настроек и справки в окне немного,
/// а кнопок на нём уже хватает. То, чем пользуются раз в месяц, не должно
/// занимать место рядом с тем, чем пользуются каждый день.
fn buildMenu(hwnd: c.HWND) void {
    const bar = c.CreateMenu();
    if (bar == null) return;

    const file_menu = c.CreatePopupMenu();
    _ = c.AppendMenuW(file_menu, c.MF_STRING, id_menu_open_dir, lang.tw("Папка с записями"));
    _ = c.AppendMenuW(file_menu, c.MF_SEPARATOR, 0, null);
    _ = c.AppendMenuW(
        file_menu,
        c.MF_POPUP,
        @intFromPtr(recentMenu(&app.recent.recorded, id_recent_base)),
        lang.tw("Недавно записанные"),
    );
    _ = c.AppendMenuW(file_menu, c.MF_SEPARATOR, 0, null);
    // Быстрый доступ к трею прямо с главного окна (просьба владельца):
    // одно действие «убрать сейчас» и переключатель «оставаться в трее»,
    // чтобы не ходить за ним в настройки.
    _ = c.AppendMenuW(file_menu, c.MF_STRING, id_menu_tray_now, lang.tw("Свернуть в трей"));
    const keep_on: c.UINT = if (app.prefs.keep_in_tray) c.MF_CHECKED else c.MF_UNCHECKED;
    _ = c.AppendMenuW(file_menu, @as(c.UINT, c.MF_STRING) | keep_on, id_menu_tray_keep, lang.tw("Оставаться в трее при закрытии"));
    _ = c.AppendMenuW(file_menu, c.MF_SEPARATOR, 0, null);
    _ = c.AppendMenuW(file_menu, c.MF_STRING, id_menu_exit, lang.tw("Выход"));
    _ = c.AppendMenuW(bar, c.MF_POPUP, @intFromPtr(file_menu), lang.tw("Файл"));

    const tools_menu = c.CreatePopupMenu();
    _ = c.AppendMenuW(tools_menu, c.MF_STRING, id_menu_settings, lang.tw("Настройки…"));
    _ = c.AppendMenuW(bar, c.MF_POPUP, @intFromPtr(tools_menu), lang.tw("Настройки"));

    // Путь захвата: обычный или съёмка самого окна (WGC). Второй берёт
    // содержимое окна, даже если поверх него лежит чужое, — ради этого он и
    // сделан; поэтому и стоит рядом с выбором окна, а не в настройках.
    const grab_menu = c.CreatePopupMenu();
    const wgc_on = app.prefs_backend == .wgc;
    _ = c.AppendMenuW(grab_menu, @as(c.UINT, c.MF_STRING) | @as(c.UINT, if (wgc_on) c.MF_UNCHECKED else c.MF_CHECKED), id_menu_grab_auto, lang.tw("Как получится (обычно)"));
    _ = c.AppendMenuW(grab_menu, @as(c.UINT, c.MF_STRING) | @as(c.UINT, if (wgc_on) c.MF_CHECKED else c.MF_UNCHECKED), id_menu_grab_wgc, lang.tw("Само окно, даже перекрытое"));
    _ = c.AppendMenuW(bar, c.MF_POPUP, @intFromPtr(grab_menu), lang.tw("Захват"));

    // Язык — своим пунктом: его ищут, не зная, где настройки, и на чужом языке.
    const lang_menu = c.CreatePopupMenu();
    const is_en = lang.get() == .en;
    _ = c.AppendMenuW(lang_menu, @as(c.UINT, c.MF_STRING) | @as(c.UINT, if (is_en) c.MF_UNCHECKED else c.MF_CHECKED), id_menu_lang_ru, wide("Ru"));
    _ = c.AppendMenuW(lang_menu, @as(c.UINT, c.MF_STRING) | @as(c.UINT, if (is_en) c.MF_CHECKED else c.MF_UNCHECKED), id_menu_lang_en, wide("En"));
    _ = c.AppendMenuW(bar, c.MF_POPUP, @intFromPtr(lang_menu), lang.tw("Язык"));

    const help_menu = c.CreatePopupMenu();
    _ = c.AppendMenuW(help_menu, c.MF_STRING, id_menu_boost, lang.tw("Чем ускорено…"));
    _ = c.AppendMenuW(help_menu, c.MF_SEPARATOR, 0, null);
    _ = c.AppendMenuW(help_menu, c.MF_STRING, id_menu_about, lang.tw("О программе"));
    _ = c.AppendMenuW(bar, c.MF_POPUP, @intFromPtr(help_menu), lang.tw("Справка"));

    _ = c.SetMenu(hwnd, bar);
}

/// Перевести подпись окна на месте, если она из таблицы переводов.
fn relabel(h: c.HWND, to: lang.Language) void {
    var wide_buf: [512]u16 = undefined;
    const n = c.GetWindowTextW(h, &wide_buf, wide_buf.len);
    if (n <= 0) return;
    var utf8: [1024]u8 = undefined;
    const len = std.unicode.utf16LeToUtf8(&utf8, wide_buf[0..@intCast(n)]) catch return;
    const next = lang.retarget(utf8[0..len], to) orelse return;
    var out: [512]u16 = undefined;
    const m = std.unicode.utf8ToUtf16Le(&out, next) catch return;
    if (m >= out.len) return;
    out[m] = 0;
    _ = c.SetWindowTextW(h, @ptrCast(&out));
}

pub fn relabelChild(h: c.HWND, lp: c.LPARAM) callconv(.winapi) c.BOOL {
    relabel(h, @enumFromInt(@as(u8, @intCast(lp))));
    return 1;
}

/// Класс окна редактора: по нему главное окно находит открытые редакторы.
pub const editor_class = "ZigRecEdit";
/// Имя сообщения «язык сменился» между окнами разных процессов (#128).
///
/// Зарегистрированное сообщение, а не WM_APP: номер WM_APP у каждого окна
/// свой, а зарегистрированный по имени одинаков во всех процессах сеанса.
const language_message_name = "ZigRecStudio.LanguageChanged";

/// Номер сообщения «язык сменился»; ноль — система его не выдала.
pub fn languageMessage() c.UINT {
    return c.RegisterWindowMessageW(wide(language_message_name));
}

/// Имя сообщения «волна движения включена/выключена» (#134).
const motion_message_name = "ZigRecMotionWave";

pub fn motionMessage() c.UINT {
    return c.RegisterWindowMessageW(wide(motion_message_name));
}

/// Сказать открытым редакторам про волну движения (#134).
///
/// Тем же способом, что и про язык: редактор — отдельный процесс, настройки
/// он читает при запуске, и без сообщения включённая галочка дошла бы до него
/// только при следующем открытии.
fn announceMotion(on: bool) void {
    if (motionMessage() == 0) return;
    _ = c.EnumWindows(postMotion, if (on) 1 else 0);
}

fn postMotion(h: c.HWND, on: c.LPARAM) callconv(.winapi) c.BOOL {
    var name: [64]u16 = undefined;
    const n = c.GetClassNameW(h, &name, name.len);
    const want = wide(editor_class);
    if (n == want.len and std.mem.eql(u16, name[0..@intCast(n)], want)) {
        _ = c.PostMessageW(h, motionMessage(), @intCast(on), 0);
    }
    return 1;
}

/// Сказать открытым редакторам, что язык сменился (#128).
///
/// Редактор — отдельный процесс и язык читает из настроек при запуске;
/// без этого сообщения открытый редактор оставался на прежнем языке до
/// следующего открытия. Шлём только окнам своего класса, не всем подряд.
fn announceLanguage(to: lang.Language) void {
    if (languageMessage() == 0) return;
    _ = c.EnumWindows(postLanguage, @intFromEnum(to));
}

fn postLanguage(h: c.HWND, code: c.LPARAM) callconv(.winapi) c.BOOL {
    var name: [64]u16 = undefined;
    const n = c.GetClassNameW(h, &name, name.len);
    const want = wide(editor_class);
    if (n == want.len and std.mem.eql(u16, name[0..@intCast(n)], want)) {
        _ = c.PostMessageW(h, languageMessage(), @intCast(code), 0);
    }
    return 1;
}

/// Сменить язык сразу (#100): подписи, меню и списки главного окна и окна
/// настроек переводятся на месте, открытые редакторы получают сообщение.
fn applyLanguage(to: lang.Language) void {
    lang.set(to);
    const code: c.LPARAM = @intFromEnum(to);
    _ = c.EnumChildWindows(app.hwnd, relabelChild, code);
    if (settings_win.hwnd != null) {
        relabel(settings_win.hwnd, to);
        _ = c.EnumChildWindows(settings_win.hwnd, relabelChild, code);
    }
    // Меню собирается заново — в нём и отметка текущего языка.
    const old = c.GetMenu(app.hwnd);
    buildMenu(app.hwnd);
    if (old != null) _ = c.DestroyMenu(old);
    _ = c.DrawMenuBar(app.hwnd);
    // Строки списков — не окна: переписываем сами, выбор сохраняем.
    const preset_at = c.SendMessageW(app.cb_preset, c.CB_GETCURSEL, 0, 0);
    _ = c.SendMessageW(app.cb_preset, c.CB_RESETCONTENT, 0, 0);
    inline for ([_][]const u8{ "текст", "видео", "максимум" }) |item| addItem(app.cb_preset, lang.t(item));
    _ = c.SendMessageW(app.cb_preset, c.CB_SETCURSEL, @bitCast(preset_at), 0);
    const mic_at = c.SendMessageW(app.cb_mic, c.CB_GETCURSEL, 0, 0);
    _ = c.SendMessageW(app.cb_mic, c.CB_DELETESTRING, 0, 0);
    _ = c.SendMessageW(app.cb_mic, c.CB_INSERTSTRING, 0, @bitCast(@intFromPtr(lang.tw(devices.default_label).ptr)));
    _ = c.SendMessageW(app.cb_mic, c.CB_SETCURSEL, @bitCast(mic_at), 0);
    // Строка состояния собрана из запомненных кусков — их тоже на новый язык,
    // иначе «готов · F9 — record» висит до следующего события.
    hotkey_note = lang.retarget(hotkey_note, to) orelse hotkey_note;
    registerAreaHotkey(app.hwnd);
    updateStatus();
    _ = c.InvalidateRect(app.hwnd, null, 1);
    announceLanguage(to);
}

/// Язык из меню: сразу в окна и в файл настроек.
fn chooseLanguage(to: lang.Language) void {
    if (lang.get() == to) return;
    app.prefs.language = to;
    _ = settings_mod.save(&app.prefs, app.home);
    applyLanguage(to);
    setText(app.status, lang.t("язык: русский"));
}

/// Выпадающий список недавних файлов.
///
/// Пропавший файл не прячем, а показываем и говорим, что его нет на месте:
/// молча исчезнувшая строка выглядит так, будто программа что-то потеряла.
/// Диск мог быть отключён, папка переименована — человек разберётся сам,
/// если ему сказать.
fn recentMenu(list: *const recent_mod.List, base_id: c_int) c.HMENU {
    const menu = c.CreatePopupMenu();
    if (menu == null) return menu;
    if (list.count == 0) {
        _ = c.AppendMenuW(menu, c.MF_STRING | c.MF_GRAYED, 0, lang.tw("пока пусто"));
        return menu;
    }

    var i: usize = 0;
    while (i < list.count) : (i += 1) {
        const path = list.at(i);
        const here = recent_mod.onDisk(path);
        var text: [400]u8 = undefined;
        const shown = std.fmt.bufPrint(&text, "{s}{s}", .{
            std.fs.path.basename(path),
            if (here) "" else lang.t("  — нет на месте"),
        }) catch std.fs.path.basename(path);

        var wide_buf: [512]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, shown) catch continue;
        if (n >= wide_buf.len) continue;
        wide_buf[n] = 0;
        // Пропавший файл виден, но не нажимается: показать и не дать
        // ткнуть — честнее, чем спрятать или открыть пустоту.
        const flags: c.UINT = if (here) c.MF_STRING else c.MF_STRING | c.MF_GRAYED;
        _ = c.AppendMenuW(
            menu,
            flags,
            @intCast(base_id + @as(c_int, @intCast(i))),
            @ptrCast(&wide_buf),
        );
    }
    return menu;
}

/// Заново собрать меню: список недавних мог пополниться.
fn rebuildMenu(hwnd: c.HWND) void {
    const old = c.GetMenu(hwnd);
    buildMenu(hwnd);
    if (old != null) _ = c.DestroyMenu(old);
    _ = c.DrawMenuBar(hwnd);
}

/// Открыть недавнюю запись в редакторе дорожек.
fn openRecent(index: usize) void {
    const path = app.recent.recorded.at(index);
    if (path.len == 0) return;
    if (!recent_mod.onDisk(path)) {
        setText(app.status, lang.t("файла нет на месте"));
        return;
    }
    openEditorWith(path);
}

/// Короткая справка про сервер MCP.
fn showServerHelp(owner: c.HWND) void {
    var wide_buf: [1024]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, lang.t(corner.help_text)) catch return;
    wide_buf[n] = 0;
    _ = c.MessageBoxW(owner, @ptrCast(&wide_buf), lang.tw("Сервер MCP"), c.MB_OK | c.MB_ICONINFORMATION);
}

/// Меню по правой кнопке на значке в трее.
///
/// Состав меню решает `tray_menu`: это чистый счёт и проверяется тестами.
/// Здесь остаётся только показать его и вернуть выбранное.
fn showTrayMenu(hwnd: c.HWND) void {
    const menu = c.CreatePopupMenu();
    if (menu == null) return;
    defer _ = c.DestroyMenu(menu);

    const p = app.rec.snapshot();
    const paused = p.state == .paused;
    var buf: [tray_menu.max_items]tray_menu.Item = undefined;
    const items = tray_menu.build(.{
        .recording = app.rec.isBusy(),
        .paused = paused,
        .has_last = app.last_path_len > 0,
    }, &buf);

    for (items, 0..) |item, i| {
        if (item == .separator) {
            _ = c.AppendMenuW(menu, c.MF_SEPARATOR, 0, null);
            continue;
        }
        var wide_buf: [128]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, item.label(paused)) catch continue;
        wide_buf[n] = 0;
        _ = c.AppendMenuW(menu, c.MF_STRING, @intCast(id_tray_base + @as(c_int, @intCast(i))), @ptrCast(&wide_buf));
    }

    var at: c.POINT = undefined;
    _ = c.GetCursorPos(&at);
    // Окно должно стать передним, иначе меню не закроется при щелчке мимо:
    // так устроены всплывающие меню у значков в трее.
    _ = c.SetForegroundWindow(hwnd);
    const chosen = c.TrackPopupMenu(
        menu,
        c.TPM_RIGHTBUTTON | c.TPM_RETURNCMD | c.TPM_NONOTIFY,
        at.x,
        at.y,
        0,
        hwnd,
        null,
    );
    if (chosen == 0) return;

    const index: usize = @intCast(chosen - id_tray_base);
    if (index >= items.len) return;
    switch (items[index]) {
        .show => {
            _ = c.ShowWindow(hwnd, c.SW_SHOW);
            _ = c.SetForegroundWindow(hwnd);
        },
        .record_area => areaKeyPressed(),
        .stop => {
            stopRecording();
            updateStatus();
        },
        .pause => togglePause(),
        .open_last => openLastFile(),
        .settings => {
            _ = c.ShowWindow(hwnd, c.SW_SHOW);
            showSettings(hwnd);
        },
        // Закрыть совсем, а не спрятать: за этим сюда и приходят.
        .exit => quit(hwnd),
        .separator => {},
    }
}

/// Закрыть программу совсем.
fn quit(hwnd: c.HWND) void {
    // «Выход» — это выход, даже когда включено «оставаться в трее».
    // Закрытие окна и выход приходят одним сообщением, и различает их
    // только этот признак.
    app.really_quit = true;
    // Начатую запись доводим до конца: бросить её на середине значило бы
    // отдать испорченный файл.
    if (app.rec.isBusy()) stopRecording();
    _ = c.PostMessageW(hwnd, c.WM_CLOSE, 0, 0);
}

/// Файлы, брошенные на окно: открываем их в редакторе.
///
/// Принимаем бросок в любом месте окна, а не только в отведённом поле:
/// поле показывает, куда целиться, но промахнуться мимо программы обиднее,
/// чем попасть не в тот её угол.
fn onDrop(drop: usize) void {
    defer dragFinish(drop);

    const count = dragQueryFileW(drop, 0xFFFFFFFF, null, 0);
    if (count == 0) return;

    var wide_buf: [1024]u16 = undefined;
    var utf8: [1024]u8 = undefined;
    var opened: u32 = 0;
    var i: c.UINT = 0;
    while (i < count) : (i += 1) {
        const n = dragQueryFileW(drop, i, &wide_buf, wide_buf.len);
        if (n == 0) continue;
        const len = std.unicode.utf16LeToUtf8(&utf8, wide_buf[0..n]) catch continue;
        openEditorWith(utf8[0..len]);
        opened += 1;
    }

    var note: [160]u8 = undefined;
    setText(app.status, lang.print(&note, "открываю в редакторе: файлов {d}", .{opened}) catch lang.t("открываю в редакторе"));
}

/// Что снимаем прямо сейчас.
///
/// Три вида съёмки в одном месте: иначе «а что будет, если выбрано и окно,
/// и область» решалось бы по-разному в записи, в подписи и на пульте.
/// Окно главнее области: его выбрали последним.
fn chosenSource() source.Source {
    if (source.stillThere(app.window_handle)) return .{ .window = app.window_handle };
    if (app.area) |a| return .{ .area = a };
    return .{ .monitor = app.settings.monitor };
}

/// Переставить область записи в точку — мышью, взявшись за красную рамку (#195).
///
/// Размер не меняется: под него уже заведён кодировщик, и перетаскивание —
/// это перенос, а не изменение размера. Место — по монитору записи: за его
/// край область не выпускаем, иначе запись уйдёт в чужие координаты. Идёт
/// и во время записи — поток берёт новое место на ближайшем кадре, и в готовом
/// видео видно, как картинка смещается.
fn placeArea(want_x: i32, want_y: i32) void {
    const now = app.area orelse return;

    const screen = source.monitorOf(now) orelse app.settings.monitor;
    const bounds = source.monitorArea(screen) orelse source.desktopArea();

    // Приводим к границам: на сколько сдвинуть — считаем разностью, чтобы
    // не потерять размер у края.
    applyArea(now.shiftWithin(want_x - now.x, want_y - now.y, bounds));
}

/// Применить новое место области: запомнить, показать и сказать потоку.
fn applyArea(moved: Rect) void {
    const now = app.area orelse return;
    if (moved.x == now.x and moved.y == now.y) return;

    app.area = moved;
    // Рамку не пересоздаём: мелькание на каждой точке движения. Двигаем
    // уже показанную — она едет за областью.
    frame_overlay.moveFrame(moved);
    // Пульт встаёт за пределами области: при её сдвиге он остался бы на ней.
    if (remote_win.visible()) moveRemote();
    // Идёт запись — просим поток взять новое место: сам он область не читает.
    if (app.rec.isBusy()) _ = app.rec.requestAreaMove(moved.x, moved.y);
    updateStatus();
}

/// Что снимаем — словами. Одно место на всех: строку состояния, ответ
/// серверу и подпись на пульте.
fn sourceWords(buf: []u8) []const u8 {
    if (chosenWindowName().len > 0) {
        return lang.print(buf, "окно «{s}»", .{chosenWindowName()}) catch lang.t("окно");
    }
    if (app.area) |a| {
        // В минимализме размер не пишем и здесь (#193): строка состояния —
        // то же место, где виден размер кадра.
        if (!app.prefs.sizeVisible()) return lang.t("область");
        return areaText(buf, a);
    }
    return lang.t("весь экран");
}

/// Прямоугольник того, что снимаем. `null` — весь экран, обводить нечего.
fn chosenRect() ?Rect {
    if (source.stillThere(app.window_handle)) {
        return source.windowArea(app.window_handle) catch null;
    }
    return app.area;
}

/// Имя выбранного окна. Пусто — окно не выбрано.
fn chosenWindowName() []const u8 {
    if (!source.stillThere(app.window_handle)) return "";
    return app.window_name[0..app.window_name_len];
}

/// Выбрать окно для записи.
///
/// Всплывающим списком, а не отдельным окном со списком: окон на рабочем
/// столе десяток, выбор занимает одно движение, и заводить ради него окно
/// с кнопками «ОК» и «Отмена» — это три лишних нажатия на каждую запись.
fn showWindowPicker(hwnd: c.HWND) void {
    var buf: [source.max_windows]source.WindowInfo = undefined;
    const list = source.listWindows(&buf);
    if (list.len == 0) {
        setText(app.status, lang.t("подходящих окон не нашлось: слишком маленькие или без заголовка"));
        return;
    }

    const menu = c.CreatePopupMenu();
    if (menu == null) return;
    defer _ = c.DestroyMenu(menu);

    // Первая строка снимает выбор: раз окно выбрали, должен быть и путь
    // обратно, иначе «весь экран» приходится искать среди кнопок.
    var wide_none: [64]u16 = undefined;
    if (std.unicode.utf8ToUtf16Le(&wide_none, lang.t("— не снимать окно, весь экран —"))) |n| {
        wide_none[n] = 0;
        _ = c.AppendMenuW(menu, c.MF_STRING, id_window_base, @ptrCast(&wide_none));
        _ = c.AppendMenuW(menu, c.MF_SEPARATOR, 0, null);
    } else |_| {}

    for (list, 0..) |it, i| {
        var line: [320]u8 = undefined;
        const text = std.fmt.bufPrint(&line, "{s}  —  {d}x{d}{s}", .{
            it.name(),
            it.area.width,
            it.area.height,
            // Свёрнутое окно показываем и помечаем: выбрать его можно,
            // и при выборе оно развернётся — снимать свёрнутое нечего.
            if (it.minimized) lang.t("  (свёрнуто)") else "",
        }) catch it.name();
        var wide_buf: [512]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch continue;
        wide_buf[n] = 0;
        const flags: c.UINT = if (it.handle == app.window_handle)
            c.MF_STRING | c.MF_CHECKED
        else
            c.MF_STRING;
        _ = c.AppendMenuW(menu, flags, @intCast(id_window_base + 1 + @as(c_int, @intCast(i))), @ptrCast(&wide_buf));
    }

    var at: c.POINT = undefined;
    _ = c.GetCursorPos(&at);
    _ = c.SetForegroundWindow(hwnd);
    const chosen = c.TrackPopupMenu(
        menu,
        c.TPM_LEFTBUTTON | c.TPM_RETURNCMD | c.TPM_NONOTIFY,
        at.x,
        at.y,
        0,
        hwnd,
        null,
    );
    if (chosen == 0) return;

    if (chosen == id_window_base) {
        app.window_handle = null;
        app.window_name_len = 0;
        updateStatus();
        return;
    }

    const index: usize = @intCast(chosen - id_window_base - 1);
    if (index >= list.len) return;
    const picked = list[index];

    // Свёрнутое окно разворачиваем: выбрать его — значит собраться его
    // снимать, а снимать у свёрнутого нечего.
    if (picked.minimized) source.restoreWindow(picked.handle);

    app.window_handle = picked.handle;
    const n = @min(picked.name().len, app.window_name.len);
    @memcpy(app.window_name[0..n], picked.name()[0..n]);
    app.window_name_len = n;
    // Окно и область — разный выбор, и держать оба значит гадать, что важнее.
    app.area = null;
    updateStatus();
}

/// Поднять пульт управления съёмкой.
///
/// Пульт встаёт за пределами снимаемой области — куда именно, решает
/// чистый счёт в `remote.zig`. Если снимают весь экран, спрятать его негде,
/// и пульт честно об этом пишет.
fn showRemote() void {
    const screen = screenRect();
    const spot = chosenRect();
    const area: remote.Rect = if (spot) |a| .{
        .x = a.x,
        .y = a.y,
        .w = @intCast(a.width),
        .h = @intCast(a.height),
    } else screen;
    remote_win.show(app.hwnd, screen, area, spot == null);
}

/// Переставить пульт под текущую область, не пересоздавая окно.
///
/// Зовётся при перетаскивании области: `showRemote` пересоздаёт окно, а это
/// на каждой точке движения мелькало бы.
fn moveRemote() void {
    const screen = screenRect();
    const spot = chosenRect();
    const area: remote.Rect = if (spot) |a| .{
        .x = a.x,
        .y = a.y,
        .w = @intCast(a.width),
        .h = @intCast(a.height),
    } else screen;
    remote_win.reposition(screen, area, spot == null);
}

/// Прямоугольник того монитора, с которого пишем.
fn screenRect() remote.Rect {
    const list = source.listMonitors(app.allocator) catch return wholeScreen();
    defer app.allocator.free(list);
    const want = sourceMonitorIndex();
    for (list) |m| {
        if (m.index != want) continue;
        const whole = remote.Rect{
            .x = m.area.x,
            .y = m.area.y,
            .w = @intCast(m.area.width),
            .h = @intCast(m.area.height),
        };
        return workArea(whole);
    }
    return wholeScreen();
}

fn wholeScreen() remote.Rect {
    return workArea(.{
        .x = 0,
        .y = 0,
        .w = c.GetSystemMetrics(c.SM_CXSCREEN),
        .h = c.GetSystemMetrics(c.SM_CYSCREEN),
    });
}

/// Рабочая область монитора: экран без панели задач.
///
/// Пульт ставится по ней, а не по всему экрану. Панель задач тоже «поверх
/// всех», и внизу справа она закрывает собой ровно тот угол, куда пульт
/// просится, — кнопки оказываются под ней и не нажимаются.
fn workArea(whole: remote.Rect) remote.Rect {
    const at: c.POINT = .{ .x = whole.x + @divTrunc(whole.w, 2), .y = whole.y + @divTrunc(whole.h, 2) };
    const mon = c.MonitorFromPoint(at, c.MONITOR_DEFAULTTONEAREST);
    if (mon == null) return whole;

    var info = std.mem.zeroes(c.MONITORINFO);
    info.cbSize = @sizeOf(c.MONITORINFO);
    if (c.GetMonitorInfoW(mon, &info) == 0) return whole;

    const work = remote.Rect{
        .x = info.rcWork.left,
        .y = info.rcWork.top,
        .w = info.rcWork.right - info.rcWork.left,
        .h = info.rcWork.bottom - info.rcWork.top,
    };
    // Рабочая область бывает пустой на странных сборках Windows — тогда
    // лучше весь экран, чем пульт нулевого размера.
    if (work.w < remote.width or work.h < remote.height) return whole;
    return work;
}

/// Показать папку с записями в проводнике.
fn openOutputDir() void {
    var wide_buf: [std.fs.max_path_bytes]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, app.out_dir) catch return;
    wide_buf[n] = 0;
    _ = c.ShellExecuteW(null, wide("open"), @ptrCast(&wide_buf), null, null, c.SW_SHOWNORMAL);
}

/// Окно «Чем ускорено».
///
/// Показывает не обещания, а то, что работает в этом сеансе, и отдельной
/// строкой — версию программы с датой сборки. Когда человек говорит
/// «тормозит», первый вопрос — что именно у него включилось.
fn showBoost(hwnd: c.HWND) void {
    var items: [boost_mod.max_items]boost_mod.Speedup = undefined;
    const list = boost_mod.list(.{ .boost = app.prefs.boost() }, &items);
    const counted = boost_mod.tally(list);

    var text: [4096]u8 = undefined;
    var w = std.Io.Writer.fixed(&text);
    lang.write(&w, "Zig-Rec Studio {s}, собрана {s}\r\n", .{
        version.VERSION,
        version.VERSION_DATE,
    }) catch {};
    lang.write(&w, "Разгон {s}. Включено {d} из {d}{s}.\r\n\r\n", .{
        if (app.prefs.boost()) lang.t("включён") else lang.t("выключен"),
        counted.on,
        counted.total,
        if (counted.failed > 0) lang.t(", из них не завелось: 1") else "",
    }) catch {};

    for (list) |it| {
        w.print("• {s} — {s}\r\n", .{ it.name, it.state() }) catch {};
        w.print("   {s}\r\n", .{it.what}) catch {};
        if (it.cost.len > 0) lang.write(&w, "   цена: {s}\r\n", .{it.cost}) catch {};
        lang.write(&w, "   чем сделано: {s}\r\n\r\n", .{it.made_by}) catch {};
    }

    var wide_buf: [8192]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, w.buffered()) catch return;
    wide_buf[n] = 0;
    _ = c.MessageBoxW(hwnd, @ptrCast(&wide_buf), lang.tw("Чем ускорено"), c.MB_OK | c.MB_ICONINFORMATION);
}

fn showAbout(hwnd: c.HWND) void {
    var buf: [1024]u8 = undefined;
    const text = lang.print(&buf,
        \\Zig-Rec Studio {s} ({s})
        \\
        \\Запись экрана в mp4, который открывается везде, и в GIF —
        \\короткой петлёй для письма. Со звуком с микрофона, с областью,
        \\обведённой мышью, и с горячей клавишей: {s}.
        \\
        \\Редактор дорожек: резка, перестановка, обрезка краёв, отмена.
        \\Видео и звук одного файла ходят вместе, пока их не развяжут.
        \\Проект сохраняется в .zigrec — при желании вместе с исходниками.
        \\
        \\Читает mp4, mov, avi, gif, wav, mp3, ogg, flac, midi.
        \\Сервер MCP даёт Claude Code управлять записью.
        \\
        \\Один файл, без установки и без зависимостей.
        \\Исходники: github.com/j0k/ZigRec-Studio
    , .{ version.VERSION, version.VERSION_DATE, app.prefs.areaKey() }) catch "Zig-Rec Studio";

    var wide_buf: [1024]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch return;
    wide_buf[n] = 0;
    _ = c.MessageBoxW(hwnd, @ptrCast(&wide_buf), lang.tw("О программе"), c.MB_OK | c.MB_ICONINFORMATION);
}

/// Открыть редактор отдельной программой.
///
/// Отдельным процессом, а не вторым окном в этом: у записи свой цикл
/// сообщений и свои горячие клавиши, и делить их с редактором — значит
/// получить окно, которое подвисает во время записи.
fn openEditor() void {
    openEditorWith("");
}

/// Открыть редактор дорожек, при желании сразу с файлом.
fn openEditorWith(file: []const u8) void {
    var exe: [std.fs.max_path_bytes]u16 = undefined;
    const n = c.GetModuleFileNameW(null, &exe, exe.len);
    if (n == 0) return;
    exe[n] = 0;

    // Командная строка: «путь» edit «файл». Буфер изменяемый —
    // CreateProcessW имеет право в него писать.
    var line: [std.fs.max_path_bytes * 2 + 32]u16 = undefined;
    var at: usize = 0;
    line[at] = '"';
    at += 1;
    @memcpy(line[at .. at + n], exe[0..n]);
    at += n;
    const tail = wide("\" edit");
    @memcpy(line[at .. at + tail.len], tail);
    at += tail.len;

    // Путь в кавычках: в нём бывают пробелы, и без кавычек редактор
    // получил бы половину имени.
    if (file.len > 0) {
        line[at] = ' ';
        at += 1;
        line[at] = '"';
        at += 1;
        if (std.unicode.utf8ToUtf16Le(line[at..], file)) |wrote| {
            at += wrote;
            line[at] = '"';
            at += 1;
        } else |_| {
            // Путь не переводится — открываем редактор пустым, а не
            // с обрезанным именем.
            at -= 2;
        }
    }
    line[at] = 0;

    // CREATE_NO_WINDOW: консоль не создаётся вовсе. Прятать её потом поздно —
    // чёрный прямоугольник успевает мигнуть.
    var si = std.mem.zeroes(c.STARTUPINFOW);
    si.cb = @sizeOf(c.STARTUPINFOW);
    var pi = std.mem.zeroes(c.PROCESS_INFORMATION);
    const ok = c.CreateProcessW(
        @ptrCast(&exe),
        @ptrCast(&line),
        null,
        null,
        0,
        c.CREATE_NO_WINDOW,
        null,
        null,
        &si,
        &pi,
    );
    if (ok == 0) {
        setText(app.status, lang.t("редактор не открылся"));
        return;
    }
    // Дескрипторы нам не нужны: редактор живёт сам по себе.
    _ = c.CloseHandle(pi.hProcess);
    _ = c.CloseHandle(pi.hThread);
}

fn toggleServer(hwnd: c.HWND) void {
    if (app.server.isRunning()) {
        app.server.stop();
    } else {
        app.server.startAt(hwnd, app.prefs.listenAddress(), app.prefs.port) catch |err| {
            app.server.failure = err;
        };
        rememberReach();
        // Даём потоку сесть на порт, чтобы лампочка сразу сказала правду,
        // а не «выключен» на первые полсекунды.
        c.Sleep(120);
    }
    refreshServerRow(hwnd);
}

/// Запомнить, по какому адресу до сервера достучаться снаружи.
fn rememberReach() void {
    var found: [interfaces.max_entries]interfaces.Entry = undefined;
    const got = interfaces.list(&found);
    const reach = interfaces.reachable(app.prefs.listenAddress(), got);
    app.reach_len = @min(reach.len, app.reach.len);
    @memcpy(app.reach[0..app.reach_len], reach[0..app.reach_len]);
}

/// Список адресов, на которых можно слушать: петля, все, каждый интерфейс.
///
/// Задача #86. Адрес своего Wi-Fi никто не помнит, а «0.0.0.0» ещё надо
/// знать. Выбор — из того, что у машины есть сейчас; набрать руками
/// по-прежнему можно.
fn showListenPicker(hwnd: c.HWND) void {
    var found: [interfaces.max_entries]interfaces.Entry = undefined;
    const got = interfaces.list(&found);
    var rows: [interfaces.max_choices]interfaces.Choice = undefined;
    const list = interfaces.choices(&rows, got);

    var cur_buf: [128]u8 = undefined;
    const current = std.mem.trim(u8, boxText(settings_win.listen_box, &cur_buf), " \t");

    const menu = c.CreatePopupMenu();
    if (menu == null) return;
    defer _ = c.DestroyMenu(menu);

    var prev: ?interfaces.Kind = null;
    for (list, 0..) |ch, i| {
        // Между группами — черта: постоянные строки, адреса интерфейсов,
        // строки IPv6. Глазу проще, когда список разбит.
        if (prev != null and prev.? != ch.kind and (ch.kind == .iface or prev.? == .iface)) {
            _ = c.AppendMenuW(menu, c.MF_SEPARATOR, 0, null);
        }
        prev = ch.kind;
        var line: [192]u8 = undefined;
        const text = ch.write(&line);
        var wide_buf: [256]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch continue;
        wide_buf[n] = 0;
        const flags: c.UINT = if (std.mem.eql(u8, ch.address, current)) c.MF_STRING | c.MF_CHECKED else c.MF_STRING;
        _ = c.AppendMenuW(menu, flags, @intCast(id_listen_base + @as(c_int, @intCast(i))), @ptrCast(&wide_buf));
    }

    var at: c.POINT = undefined;
    _ = c.GetCursorPos(&at);
    _ = c.SetForegroundWindow(hwnd);
    const chosen = c.TrackPopupMenu(menu, c.TPM_LEFTBUTTON | c.TPM_RETURNCMD | c.TPM_NONOTIFY, at.x, at.y, 0, hwnd, null);
    if (chosen < id_listen_base) return;
    const index: usize = @intCast(chosen - id_listen_base);
    if (index >= list.len) return;
    setText(settings_win.listen_box, list[index].address);
}

// ------------------------------------------------------ микрофон и проба (#22)

/// Где будет круг в превью: прямоугольник нынешнего источника на столе.
fn previewRect() Rect {
    if (chosenRect()) |a| return a;
    return recordScreen();
}

/// Показать или спрятать черновик кадра. Открытие — идемпотентное:
/// вызывается и по таймеру, и от каждой настройки, а окно само решает,
/// что ему менять, а что и так уже стоит.
fn syncCamPreview() void {
    if (!app.prefs.cam_on or !app.prefs.cam_preview or app.rec.isBusy()) {
        cam_preview.close();
        return;
    }
    cam_preview.open(app.hwnd, .{
        .title = lang.t("ZigRec - превью"),
        .area = previewRect(),
        .device_id = app.prefs.camDevice(),
        .cam_w = app.prefs.cam_w,
        .cam_h = app.prefs.cam_h,
        .size_pct = app.prefs.cam_size,
        .margin_pct = app.prefs.cam_margin,
        .corner = app.prefs.cam_corner,
        .mirror = app.prefs.cam_mirror,
        .border = app.prefs.cam_border,
        .fx = app.prefs.cam_fx,
        .fy = app.prefs.cam_fy,
    });
}

/// Заполнить список разрешений выбранной камеры. Первый пункт — «авто»:
/// устройство само отдаёт разумную середину, и это годный выбор.
fn fillCamResList() void {
    app.cam_mode_count = camera.modesOf(app.prefs.camDevice(), &app.cam_modes).len;
    _ = c.SendMessageW(app.cb_cam_res, c.CB_RESETCONTENT, 0, 0);
    addItem(app.cb_cam_res, lang.t("авто"));
    var buf: [24]u8 = undefined;
    var chosen: usize = 0;
    for (app.cam_modes[0..app.cam_mode_count], 0..) |mode, i| {
        const text = std.fmt.bufPrint(&buf, "{d}×{d}", .{ mode.width, mode.height }) catch "";
        addItem(app.cb_cam_res, text);
        if (mode.width == app.prefs.cam_w and mode.height == app.prefs.cam_h) chosen = i + 1;
    }
    _ = c.SendMessageW(app.cb_cam_res, c.CB_SETCURSEL, @intCast(chosen), 0);
}

/// Выбрали разрешение камеры: запомнить. Ноль в обоих полях — «авто».
fn onCamResChosen() void {
    const sel = c.SendMessageW(app.cb_cam_res, c.CB_GETCURSEL, 0, 0);
    if (sel >= 1 and @as(usize, @intCast(sel)) - 1 < app.cam_mode_count) {
        const mode = app.cam_modes[@as(usize, @intCast(sel)) - 1];
        app.prefs.cam_w = @intCast(mode.width);
        app.prefs.cam_h = @intCast(mode.height);
    } else {
        app.prefs.cam_w = 0;
        app.prefs.cam_h = 0;
    }
    if (!settings_mod.save(&app.prefs, app.home)) setText(app.status, lang.t("выбор камеры не сохранился: папка недоступна"));
    syncCamPreview();
}

/// Номер угла в списке «Угол»: порядок тот же, что в `bubble.Corner`.
fn cornerIndex(side: bubble.Corner) usize {
    return switch (side) {
        .bottom_right => 0,
        .bottom_left => 1,
        .top_right => 2,
        .top_left => 3,
    };
}

/// Заполнить список камер и показать запомненный выбор.
fn fillCamList() void {
    app.cam_count = camera.list(&app.cam_list).len;
    _ = c.SendMessageW(app.cb_cam, c.CB_RESETCONTENT, 0, 0);
    addItem(app.cb_cam, lang.t(camera.default_label));
    for (app.cam_list[0..app.cam_count]) |*d| addItem(app.cb_cam, d.deviceName());
    // Запомненной камеры нет — выбираем «по умолчанию», но настройку
    // не стираем: камеру могли просто выдернуть и воткнуть обратно.
    const chosen = camera.indexOf(app.cam_list[0..app.cam_count], app.prefs.camDevice());
    _ = c.SendMessageW(app.cb_cam, c.CB_SETCURSEL, if (chosen) |i| i + 1 else 0, 0);
    if (chosen == null and app.prefs.camDevice().len > 0) setText(app.status, lang.t(camera.missing_label));
}

/// Выбрали камеру: запомнить. Запись берёт её при следующем нажатии
/// «Стоп/Запись» — менять камеру на середине значит подменить лицо.
fn onCamChosen() void {
    const sel = c.SendMessageW(app.cb_cam, c.CB_GETCURSEL, 0, 0);
    const id: []const u8 = if (sel >= 1 and @as(usize, @intCast(sel)) - 1 < app.cam_count)
        app.cam_list[@as(usize, @intCast(sel)) - 1].deviceId()
    else
        "";
    app.prefs.setCamDevice(id);
    if (!settings_mod.save(&app.prefs, app.home)) setText(app.status, lang.t("выбор камеры не сохранился: папка недоступна"));
    // У каждой камеры свой список разрешений — перечитать его.
    fillCamResList();
    syncCamPreview();
}

/// Угол кружка: четыре положения, как в подкастах. Список короткий,
/// поэтому порядок — тот же, что у `bubble.Corner`.
fn onCamCornerChosen() void {
    const sel = c.SendMessageW(app.cb_cam_corner, c.CB_GETCURSEL, 0, 0);
    // Угол — это «поставь туда»: ручная позиция больше не главная.
    app.prefs.cam_fx = -1;
    app.prefs.cam_fy = -1;
    app.prefs.cam_corner = switch (sel) {
        0 => .bottom_right,
        1 => .bottom_left,
        2 => .top_right,
        else => .top_left,
    };
    if (!settings_mod.save(&app.prefs, app.home)) setText(app.status, lang.t("выбор камеры не сохранился: папка недоступна"));
    syncCamPreview();
}

/// Размер кружка: ползунок от пяти до ста процентов высоты кадра.
fn onCamSizeMoved() void {
    const pos = c.SendMessageW(app.sl_cam_size, tbm_getpos, 0, 0);
    app.prefs.cam_size = @intCast(std.math.clamp(pos, 5, bubble.max_size_pct));
    showCamSize();
    if (!settings_mod.save(&app.prefs, app.home)) setText(app.status, lang.t("выбор камеры не сохранился: папка недоступна"));
    syncCamPreview();
}

/// Проценты рядом с ползунком: без числа «22» ничего не говорит.
fn showCamSize() void {
    var buf: [16]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, "{d} %", .{app.prefs.cam_size}) catch "";
    setText(app.lbl_cam_pct, text);
}

/// Заполнить список микрофонов и отметить запомненный.
fn fillMicList() void {
    app.mic_count = devices.list(&app.mic_list).len;
    _ = c.SendMessageW(app.cb_mic, c.CB_RESETCONTENT, 0, 0);
    addItem(app.cb_mic, lang.t(devices.default_label));
    for (app.mic_list[0..app.mic_count]) |*d| addItem(app.cb_mic, d.deviceName());
    // Запомненного нет среди включённых — выбираем «по умолчанию», но
    // настройку не трогаем: гарнитуру могли просто ещё не воткнуть.
    const chosen = devices.indexOf(app.mic_list[0..app.mic_count], app.prefs.micDevice());
    _ = c.SendMessageW(app.cb_mic, c.CB_SETCURSEL, if (chosen) |i| i + 1 else 0, 0);
    if (chosen == null and app.prefs.micDevice().len > 0) setText(app.status, lang.t(devices.missing_label));
    app.microphone.useDevice(app.prefs.micDevice());
}

/// Выбрали микрофон: запомнить и переключить индикатор на него.
fn onMicChosen() void {
    const sel = c.SendMessageW(app.cb_mic, c.CB_GETCURSEL, 0, 0);
    const id: []const u8 = if (sel >= 1 and @as(usize, @intCast(sel)) - 1 < app.mic_count)
        app.mic_list[@as(usize, @intCast(sel)) - 1].deviceId()
    else
        "";
    app.prefs.setMicDevice(id);
    app.microphone.useDevice(id);
    if (!settings_mod.save(&app.prefs, app.home)) setText(app.status, lang.t("выбор микрофона не сохранился: папка недоступна"));
    // Индикатор слушает старый — перезапустить на новый.
    if (app.sound_on and app.microphone.isRunning()) {
        app.microphone.stop();
        app.microphone.start() catch {};
    }
}

/// Проба: пять секунд пишем, потом отдаём в колонки.
fn startProbe(hwnd: c.HWND) void {
    if (app.probe.busy()) return;
    if (app.rec.isBusy()) {
        setText(app.status, lang.t("во время записи проба недоступна"));
        return;
    }
    if (app.probe_track == null) {
        app.probe_track = app.allocator.create(sound_track.Track) catch {
            setText(app.status, lang.t("не хватило памяти под пробу"));
            return;
        };
        app.probe_track.?.* = .{};
    }
    app.probe_track.?.reset();
    app.probe_samples.clearRetainingCapacity();

    // Индикатор и проба делят один захват: на время пробы он пишет
    // в кольцо для файла, потом вернётся к одному индикатору.
    app.meter_was_on = app.microphone.isRunning();
    if (app.meter_was_on) app.microphone.stop();
    app.microphone.track = app.probe_track;
    app.microphone.track_rate = mic_rate;
    app.probe.start(win32.nowNs());
    app.microphone.start() catch |err| {
        app.microphone.track = null;
        app.probe.fail(win32.nowNs(), errors.explain(err));
        restoreMeter(hwnd);
        updateStatus();
        return;
    };
    _ = c.SetTimer(hwnd, timer_probe, 50, null);
    _ = c.EnableWindow(app.btn_probe, 0);
    updateStatus();
}

/// Забрать накопленное из кольца: и по такту, и в конце.
fn drainProbe() void {
    const ring = app.probe_track orelse return;
    var chunk: [4096]i16 = undefined;
    while (true) {
        const got = ring.pop(&chunk);
        if (got == 0) break;
        app.probe.feed(chunk[0..got]);
        app.probe_samples.appendSlice(app.allocator, chunk[0..got]) catch break;
    }
}

fn onProbeTick(hwnd: c.HWND) void {
    const now = win32.nowNs();
    switch (app.probe.state) {
        .recording => {
            drainProbe();
            // Микрофон мог не подняться уже в потоке.
            if (app.microphone.failure) |err| {
                app.microphone.stop();
                app.microphone.track = null;
                app.probe.fail(now, errors.explain(err));
                restoreMeter(hwnd);
            } else if (app.probe.tick(now) == .stop_recording) {
                app.microphone.stop();
                app.microphone.track = null;
                drainProbe();
                app.probe.recorded(now);
                if (app.probe.state == .playing) {
                    app.probe_thread = std.Thread.spawn(.{}, probePlayer, .{hwnd}) catch null;
                    if (app.probe_thread == null) {
                        app.probe.fail(now, lang.t("не удалось завести воспроизведение"));
                        restoreMeter(hwnd);
                    }
                } else {
                    restoreMeter(hwnd);
                }
            }
        },
        .done, .failed => if (app.probe.tick(now) == .forget) {
            app.probe.forget();
            _ = c.KillTimer(hwnd, timer_probe);
        },
        else => {},
    }
    updateStatus();
}

/// Отдать записанное в колонки. Свой поток: воспроизведение ждёт
/// до конца, а окно ждать не должно.
fn probePlayer(hwnd: c.HWND) void {
    const failed = if (play.playSamples(app.probe_samples.items, mic_rate)) false else |_| true;
    _ = c.PostMessageW(hwnd, wm_probe_played, if (failed) 1 else 0, 0);
}

fn onProbePlayed(hwnd: c.HWND) void {
    if (app.probe_thread) |t| {
        t.join();
        app.probe_thread = null;
    }
    const now = win32.nowNs();
    if (app.probe.state == .playing) app.probe.played(now);
    restoreMeter(hwnd);
    updateStatus();
}

/// Вернуть индикатор, если он работал до пробы.
fn restoreMeter(hwnd: c.HWND) void {
    _ = c.EnableWindow(app.btn_probe, 1);
    if (app.meter_was_on and app.sound_on and !app.microphone.isRunning()) {
        app.microphone.track = null;
        app.microphone.start() catch {};
    }
    _ = hwnd;
}

/// Исполнить просьбу, пришедшую снаружи. Работает в потоке окна: запись
/// заводится и останавливается только отсюда, из одного места.
/// Показать в списке окна те же кадры в секунду, что в настройках (#108).
fn showFps(fps: u32) void {
    const items = [_]u32{ 15, 24, 30, 60, 120 };
    for (items, 0..) |item, i| {
        if (item == fps) {
            _ = c.SendMessageW(app.cb_fps, c.CB_SETCURSEL, i, 0);
            return;
        }
    }
}

/// То же для качества.
fn showPreset(preset: @TypeOf(app.settings.preset)) void {
    const at: usize = switch (preset) {
        .text_ui => 0,
        .video => 1,
        .max => 2,
    };
    _ = c.SendMessageW(app.cb_preset, c.CB_SETCURSEL, at, 0);
}

/// Долгое дело: экспорт или сведение звука (#110).
///
/// Правило пришло из #102: окно обслуживает просьбы в своём потоке
/// сообщений, и делать в нём что-то долгое нельзя — окно замрёт, как
/// замирало на «Стоп». Поэтому дело уходит в свой поток, а просьба
/// получает ответ сразу; как оно идёт, рассказывает `job_status`.
const Job = struct {
    const Kind = enum { none, export_mp4, mixdown };

    kind: Kind = .none,
    thread: ?std.Thread = null,
    running: std.atomic.Value(bool) = .init(false),
    ok: std.atomic.Value(bool) = .init(false),
    started_ns: u64 = 0,
    finished_ns: std.atomic.Value(u64) = .init(0),
    /// Что делаем и чем кончилось — словами.
    message: [512]u8 = @splat(0),
    message_len: std.atomic.Value(usize) = .init(0),
    in_path: [std.fs.max_path_bytes]u8 = @splat(0),
    in_len: usize = 0,
    out_path: [std.fs.max_path_bytes]u8 = @splat(0),
    out_len: usize = 0,
    from_ns: u64 = 0,
    to_ns: u64 = 0,
    burn: bool = false,

    fn busy(self: *const Job) bool {
        return self.running.load(.acquire);
    }

    fn say(self: *Job, text: []const u8) void {
        const n = @min(text.len, self.message.len);
        @memcpy(self.message[0..n], text[0..n]);
        self.message_len.store(n, .release);
    }

    fn said(self: *const Job) []const u8 {
        return self.message[0..self.message_len.load(.acquire)];
    }

    fn source(self: *const Job) []const u8 {
        return self.in_path[0..self.in_len];
    }

    fn target(self: *const Job) []const u8 {
        return self.out_path[0..self.out_len];
    }

    /// Забрать поток, если он уже кончился: `join` на живом потоке — это
    /// то самое ожидание в потоке окна, которого мы избегаем.
    fn reap(self: *Job) void {
        if (self.busy()) return;
        if (self.thread) |t| {
            t.join();
            self.thread = null;
        }
    }

    fn start(self: *Job, kind: Kind, in_path: []const u8, out_path: []const u8) !void {
        self.reap();
        if (self.busy()) return error.Busy;
        self.kind = kind;
        self.in_len = @min(in_path.len, self.in_path.len);
        @memcpy(self.in_path[0..self.in_len], in_path[0..self.in_len]);
        self.out_len = @min(out_path.len, self.out_path.len);
        @memcpy(self.out_path[0..self.out_len], out_path[0..self.out_len]);
        self.started_ns = win32.nowNs();
        self.finished_ns.store(0, .monotonic);
        self.ok.store(false, .monotonic);
        self.say("идёт");
        self.running.store(true, .release);
        self.thread = std.Thread.spawn(.{}, work, .{self}) catch |err| {
            self.running.store(false, .release);
            self.say("поток не завёлся");
            return err;
        };
    }

    fn work(self: *Job) void {
        defer {
            self.finished_ns.store(win32.nowNs(), .monotonic);
            self.running.store(false, .release);
        }
        var threaded: std.Io.Threaded = .init(app.allocator, .{});
        defer threaded.deinit();
        const io = threaded.io();

        var ready = prepare.fromPath(app.allocator, io, self.source(), self.from_ns, self.to_ns) catch |err| {
            var buf: [256]u8 = undefined;
            self.say(std.fmt.bufPrint(&buf, "не вышло: {s} не разбирается ({s})", .{ self.source(), @errorName(err) }) catch "не вышло");
            return;
        };
        defer ready.deinit();

        switch (self.kind) {
            .export_mp4 => {
                const summary = export_mod.runWith(
                    app.allocator,
                    ready.project,
                    ready.keys,
                    ready.audio,
                    ready.layers,
                    self.burn,
                    self.target(),
                ) catch |err| {
                    var buf: [256]u8 = undefined;
                    self.say(std.fmt.bufPrint(&buf, "экспорт не вышел: {s}", .{@errorName(err)}) catch "экспорт не вышел");
                    return;
                };
                var buf: [256]u8 = undefined;
                self.say(std.fmt.bufPrint(&buf, "готово: {s}, кадров {d}, {d:.1} с — {s}", .{
                    if (summary.mode == .passthrough) "без перекодирования" else "с перекодированием",
                    summary.frames,
                    @as(f64, @floatFromInt(summary.duration_ns)) / @as(f64, std.time.ns_per_s),
                    self.target(),
                }) catch "готово");
                self.ok.store(true, .monotonic);
            },
            .mixdown => {
                const rate: u32 = 48_000;
                const total = mixdown.totalSamples(ready.project, rate);
                if (total == 0) {
                    self.say("сводить нечего: в проекте нет звука");
                    return;
                }
                const out = app.allocator.alloc(i16, total) catch {
                    self.say("не хватило памяти под смесь");
                    return;
                };
                defer app.allocator.free(out);
                mixdown.mix(ready.project, rate, ready.audio, out);

                var file = std.Io.Dir.cwd().createFile(io, self.target(), .{}) catch |err| {
                    var buf: [256]u8 = undefined;
                    self.say(std.fmt.bufPrint(&buf, "файл не создался: {s}", .{@errorName(err)}) catch "файл не создался");
                    return;
                };
                defer file.close(io);
                var wbuf: [64 * 1024]u8 = undefined;
                var fw = file.writer(io, &wbuf);
                zigwav.write(&fw.interface, rate, 1, out) catch {
                    self.say("смесь не записалась");
                    return;
                };
                fw.interface.flush() catch {};
                var buf: [256]u8 = undefined;
                self.say(std.fmt.bufPrint(&buf, "готово: {d:.1} с звука — {s}", .{
                    @as(f64, @floatFromInt(out.len)) / @as(f64, @floatFromInt(rate)),
                    self.target(),
                }) catch "готово");
                self.ok.store(true, .monotonic);
            },
            .none => {},
        }
    }
};

var job: Job = .{};

/// Проект под просьбу: `.zrs` читается как есть, запись становится
/// проектом из одного куска (#110).
fn describeProject(path: []const u8, w: *std.Io.Writer) bool {
    var threaded: std.Io.Threaded = .init(app.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();
    var ready = prepare.fromPath(app.allocator, io, path, 0, 0) catch |err| {
        w.print("{s} не разбирается: {s}", .{ path, @errorName(err) }) catch {};
        return false;
    };
    defer ready.deinit();
    const p = ready.project;

    w.print("{s}\n", .{path}) catch {};
    w.print("длительность: {d:.2} с\n", .{@as(f64, @floatFromInt(p.durationNs())) / @as(f64, std.time.ns_per_s)}) catch {};
    w.print("исходников: {d}\n", .{p.sourceList().len}) catch {};
    for (p.sourceList(), 0..) |src, i| {
        w.print("  {d}: {s}, {d:.2} с\n", .{ i, src.fullPath(), @as(f64, @floatFromInt(src.duration_ns)) / @as(f64, std.time.ns_per_s) }) catch {};
    }
    w.print("дорожек: {d}\n", .{p.trackList().len}) catch {};
    for (p.trackList(), 0..) |track, ti| {
        w.print("  {d}: {s} «{s}», кусков {d}\n", .{ ti, @tagName(track.kind), track.title(), track.list().len }) catch {};
        for (track.list()) |clip| {
            w.print("     {d:.2}–{d:.2} с из исходника {d} (с {d:.2} с)\n", .{
                @as(f64, @floatFromInt(clip.at_ns)) / @as(f64, std.time.ns_per_s),
                @as(f64, @floatFromInt(clip.at_ns + clip.len_ns)) / @as(f64, std.time.ns_per_s),
                clip.source,
                @as(f64, @floatFromInt(clip.in_ns)) / @as(f64, std.time.ns_per_s),
            }) catch {};
        }
    }
    w.print("меток: {d}, аннотаций: {d}\n", .{ p.marks.count, p.annotations.count }) catch {};
    // Чем обойдётся экспорт — то, ради чего чаще всего и спрашивают.
    const plan = export_mod.planWith(p, ready.keys, ready.layers, false);
    w.print("экспорт пойдёт {s} (кусков {d}, не по ключу {d})\n", .{
        if (plan.mode == .passthrough) "без перекодирования" else "с перекодированием",
        plan.clips,
        plan.off_key,
    }) catch {};
    return true;
}

/// Открыть проект `.zrs` для правки (#112).
///
/// Возвращает проект в куче — на стеке он не помещается — или `null`,
/// сказав в ответ, почему не вышло. Отдавший проект обязан его освободить.
fn openProjectFile(io: std.Io, path: []const u8, w: *std.Io.Writer, call: *control.Call) ?*timeline.Project {
    if (!std.mem.endsWith(u8, path, ".zrs")) {
        call.failed = true;
        call.say("править можно только проект .zrs; запись сначала откройте в редакторе и сохраните проектом");
        return null;
    }
    const project = app.allocator.create(timeline.Project) catch {
        call.failed = true;
        call.say("не хватило памяти под проект");
        return null;
    };
    project.* = .{};
    const base = std.fs.path.dirname(path) orelse ".";
    const data = std.Io.Dir.cwd().readFileAlloc(io, path, app.allocator, .limited(8 << 20)) catch |err| {
        app.allocator.destroy(project);
        call.failed = true;
        w.print("{s} не читается: {s}", .{ path, @errorName(err) }) catch {};
        call.say(w.buffered());
        return null;
    };
    defer app.allocator.free(data);
    project_file.read(project, data, base) catch |err| {
        app.allocator.destroy(project);
        call.failed = true;
        w.print("{s} не разбирается как проект: {s}", .{ path, @errorName(err) }) catch {};
        call.say(w.buffered());
        return null;
    };
    return project;
}

/// Записать проект обратно в тот же файл (#112).
fn saveProjectFile(io: std.Io, project: *const timeline.Project, path: []const u8, w: *std.Io.Writer, call: *control.Call) bool {
    const base = std.fs.path.dirname(path) orelse ".";
    var file = std.Io.Dir.cwd().createFile(io, path, .{}) catch |err| {
        call.failed = true;
        w.print("проект не сохранился: {s}", .{@errorName(err)}) catch {};
        call.say(w.buffered());
        return false;
    };
    defer file.close(io);
    var buf: [64 * 1024]u8 = undefined;
    var fw = file.writer(io, &buf);
    project_file.write(project, &fw.interface, base) catch {
        call.failed = true;
        call.say("проект не дописался");
        return false;
    };
    fw.interface.flush() catch {};
    return true;
}

/// Метки проекта по просьбе (#112).
fn editMarks(req: mcp.NoteEdit, w: *std.Io.Writer, call: *control.Call) void {
    const path = req.path orelse {
        call.failed = true;
        call.say("нужен путь к проекту .zrs");
        return;
    };
    var threaded: std.Io.Threaded = .init(app.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();
    const project = openProjectFile(io, path, w, call) orelse return;
    defer app.allocator.destroy(project);

    const action = req.action orelse "list";
    const at_ns: u64 = if (req.at) |sec| @intFromFloat(@max(sec, 0) * @as(f64, std.time.ns_per_s)) else 0;

    if (std.mem.eql(u8, action, "list")) {
        w.print("меток: {d}\n", .{project.marks.count}) catch {};
        for (project.marks.items[0..project.marks.count], 0..) |m, i| {
            w.print("  {d}: {d:.2} с, {s}, «{s}»{s}{s}\n", .{
                i,
                @as(f64, @floatFromInt(m.at_ns)) / @as(f64, std.time.ns_per_s),
                @tagName(m.colour),
                m.title(),
                if (m.comment().len > 0) " — " else "",
                m.comment(),
            }) catch {};
        }
        call.say(w.buffered());
        return;
    }

    const done: anyerror!void = blk: {
        if (std.mem.eql(u8, action, "add")) {
            const colour: marks_mod.Colour = if (req.colour) |name|
                (colourEnumByName(name) orelse break :blk error.BadColour)
            else
                .yellow;
            _ = project.addMark(at_ns, colour, req.text orelse "") catch |err| break :blk err;
            break :blk {};
        }
        const index = req.index orelse break :blk error.NeedIndex;
        if (std.mem.eql(u8, action, "remove")) {
            break :blk project.removeMark(index);
        } else if (std.mem.eql(u8, action, "move")) {
            _ = project.moveMark(index, at_ns) catch |err| break :blk err;
            break :blk {};
        } else if (std.mem.eql(u8, action, "text")) {
            // Имя метки — то, что видно на линейке; его и правим.
            break :blk project.renameMark(index, req.text orelse "");
        }
        break :blk error.BadAction;
    };
    done catch |err| {
        call.failed = true;
        w.print("не вышло: {s}", .{@errorName(err)}) catch {};
        call.say(w.buffered());
        return;
    };

    if (!saveProjectFile(io, project, path, w, call)) return;
    w.print("{s}: {s}; меток теперь {d}", .{ path, action, project.marks.count }) catch {};
    call.say(w.buffered());
}

/// Аннотации проекта по просьбе (#112).
fn editAnnotations(req: mcp.NoteEdit, w: *std.Io.Writer, call: *control.Call) void {
    const path = req.path orelse {
        call.failed = true;
        call.say("нужен путь к проекту .zrs");
        return;
    };
    var threaded: std.Io.Threaded = .init(app.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();
    const project = openProjectFile(io, path, w, call) orelse return;
    defer app.allocator.destroy(project);

    const action = req.action orelse "list";
    const at_ns: u64 = if (req.at) |sec| @intFromFloat(@max(sec, 0) * @as(f64, std.time.ns_per_s)) else 0;

    if (std.mem.eql(u8, action, "list")) {
        w.print("аннотаций: {d}\n", .{project.annotations.count}) catch {};
        for (project.annotations.items[0..project.annotations.count], 0..) |a, i| {
            w.print("  {d}: {d:.2}–{d:.2} с, {s}, {s}, в ({d},{d})‰, «{s}»\n", .{
                i,
                @as(f64, @floatFromInt(a.at_ns)) / @as(f64, std.time.ns_per_s),
                @as(f64, @floatFromInt(a.at_ns + a.len_ns)) / @as(f64, std.time.ns_per_s),
                @tagName(a.kind),
                @tagName(a.colour),
                a.x,
                a.y,
                a.title(),
            }) catch {};
        }
        call.say(w.buffered());
        return;
    }

    const done: anyerror!void = blk: {
        if (std.mem.eql(u8, action, "add")) {
            var made = annotations.Annotation{
                .at_ns = at_ns,
                .len_ns = if (req.seconds) |sec| @intFromFloat(@max(sec, 0.25) * @as(f64, std.time.ns_per_s)) else 3 * std.time.ns_per_s,
                .x = std.math.clamp(req.x orelse 500, 0, annotations.per_mille),
                .y = std.math.clamp(req.y orelse 500, 0, annotations.per_mille),
                .x2 = std.math.clamp(req.x2 orelse 700, 0, annotations.per_mille),
                .y2 = std.math.clamp(req.y2 orelse 700, 0, annotations.per_mille),
            };
            if (req.kind) |kind| {
                made.kind = if (std.mem.eql(u8, kind, "arrow"))
                    .arrow
                else if (std.mem.eql(u8, kind, "callout"))
                    .callout
                else if (std.mem.eql(u8, kind, "text"))
                    .text
                else
                    break :blk error.BadKind;
            }
            if (req.colour) |name| made.colour = colourEnumByName(name) orelse break :blk error.BadColour;
            if (req.text) |text| made.setText(text);
            _ = project.addAnnotation(made) catch |err| break :blk err;
            break :blk {};
        }
        const index = req.index orelse break :blk error.NeedIndex;
        if (std.mem.eql(u8, action, "remove")) {
            break :blk project.removeAnnotation(index);
        } else if (std.mem.eql(u8, action, "move")) {
            _ = project.moveAnnotation(index, at_ns) catch |err| break :blk err;
            break :blk {};
        } else if (std.mem.eql(u8, action, "text")) {
            break :blk project.setAnnotationText(index, req.text orelse "");
        }
        break :blk error.BadAction;
    };
    done catch |err| {
        call.failed = true;
        w.print("не вышло: {s}", .{@errorName(err)}) catch {};
        call.say(w.buffered());
        return;
    };

    if (!saveProjectFile(io, project, path, w, call)) return;
    w.print("{s}: {s}; аннотаций теперь {d}", .{ path, action, project.annotations.count }) catch {};
    call.say(w.buffered());
}

/// Цвет по имени — тот же список, что у надписей во время записи (#107).
fn colourEnumByName(name: []const u8) ?marks_mod.Colour {
    const index = colourByName(name) orelse return null;
    return @enumFromInt(index);
}

/// Убрать кусок, который стоит в этот момент (#110).
///
/// Просьба называет время, а не номер куска: номера знает только тот, кто
/// уже посмотрел проект, а время видно на записи.
fn removeClipAt(project: *timeline.Project, track: usize, at_ns: u64) !void {
    for (project.tracks[track].list(), 0..) |clip, i| {
        if (at_ns >= clip.at_ns and at_ns < clip.at_ns + clip.len_ns) {
            return project.removeClip(track, i);
        }
    }
    return error.NoSuchThing;
}

/// Резать проект по просьбе и сохранить его (#110).
///
/// Правится файл проекта, а не то, что открыто в редакторе: у редактора
/// своё окно, своя отмена и свой несохранённый вид. Две правки одного
/// проекта с двух сторон разошлись бы молча, и чья-то работа пропала бы.
fn editProject(req: mcp.ProjectEdit, w: *std.Io.Writer, call: *control.Call) void {
    const path = req.path orelse {
        call.failed = true;
        call.say("нужен путь к проекту .zrs");
        return;
    };
    if (!std.mem.endsWith(u8, path, ".zrs")) {
        call.failed = true;
        call.say("резать можно только проект .zrs; запись сначала откройте в редакторе и сохраните проектом");
        return;
    }
    const action = req.action orelse {
        call.failed = true;
        call.say("нужно action: split, delete, ripple или compact");
        return;
    };

    var threaded: std.Io.Threaded = .init(app.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();

    const project = app.allocator.create(timeline.Project) catch {
        call.failed = true;
        call.say("не хватило памяти под проект");
        return;
    };
    defer app.allocator.destroy(project);
    project.* = .{};

    const base = std.fs.path.dirname(path) orelse ".";
    const data = std.Io.Dir.cwd().readFileAlloc(io, path, app.allocator, .limited(8 << 20)) catch |err| {
        call.failed = true;
        w.print("{s} не читается: {s}", .{ path, @errorName(err) }) catch {};
        call.say(w.buffered());
        return;
    };
    defer app.allocator.free(data);
    project_file.read(project, data, base) catch |err| {
        call.failed = true;
        w.print("{s} не разбирается как проект: {s}", .{ path, @errorName(err) }) catch {};
        call.say(w.buffered());
        return;
    };

    // Дорожка: названная или первая видеодорожка — та, с которой обычно и
    // работают; звук идёт за ней связанными кусками.
    const track: usize = blk: {
        if (req.track) |n| break :blk n;
        for (project.trackList(), 0..) |t, i| {
            if (t.kind == .video) break :blk i;
        }
        break :blk 0;
    };
    if (track >= project.trackList().len) {
        call.failed = true;
        w.print("дорожки {d} нет: их всего {d}", .{ track, project.trackList().len }) catch {};
        call.say(w.buffered());
        return;
    }
    const at_ns: u64 = if (req.at) |sec| @intFromFloat(@max(sec, 0) * @as(f64, std.time.ns_per_s)) else 0;
    const to_ns: u64 = if (req.to) |sec| @intFromFloat(@max(sec, 0) * @as(f64, std.time.ns_per_s)) else 0;

    const done = if (std.mem.eql(u8, action, "split"))
        project.split(track, at_ns)
    else if (std.mem.eql(u8, action, "delete"))
        removeClipAt(project, track, at_ns)
    else if (std.mem.eql(u8, action, "ripple"))
        project.ripple(track, at_ns, to_ns)
    else if (std.mem.eql(u8, action, "compact"))
        project.compact(track)
    else {
        call.failed = true;
        call.say("action бывает split, delete, ripple или compact");
        return;
    };
    done catch |err| {
        call.failed = true;
        w.print("не вышло: {s}", .{@errorName(err)}) catch {};
        call.say(w.buffered());
        return;
    };

    var file = std.Io.Dir.cwd().createFile(io, path, .{}) catch |err| {
        call.failed = true;
        w.print("проект не сохранился: {s}", .{@errorName(err)}) catch {};
        call.say(w.buffered());
        return;
    };
    defer file.close(io);
    var buf: [64 * 1024]u8 = undefined;
    var fw = file.writer(io, &buf);
    project_file.write(project, &fw.interface, base) catch {
        call.failed = true;
        call.say("проект не дописался");
        return;
    };
    fw.interface.flush() catch {};

    w.print("{s}: {s} на дорожке {d}; кусков там теперь {d}, проект {d:.2} с", .{
        path,
        action,
        track,
        project.tracks[track].list().len,
        @as(f64, @floatFromInt(project.durationNs())) / @as(f64, std.time.ns_per_s),
    }) catch {};
    call.say(w.buffered());
}

/// Снимок экрана в png (#109).
///
/// Через GDI, а не DXGI: дубликация отдаёт кадр только когда рабочий стол
/// изменился, а снимок нужен сейчас, даже если на экране ничего не двигалось
/// целую минуту. `always_frames` у GDI как раз это и означает.
///
/// Возвращает путь к готовому файлу; при неудаче пишет причину в `w`.
fn takeShot(req: mcp.Shot, out_path: []u8, w: *std.Io.Writer) ?[]const u8 {
    var src: source.Source = .{ .monitor = req.monitor orelse 0 };
    if (req.area) |text| {
        const rect = source.parseArea(text) orelse {
            w.print("область задаётся четырьмя числами: x,y,ширина,высота", .{}) catch {};
            return null;
        };
        src = .{ .area = rect };
    } else if (req.window) |title| {
        const hwnd = source.findWindow(title) catch {
            w.print("окно с заголовком «{s}» не найдено", .{title}) catch {};
            return null;
        };
        src = .{ .window = hwnd };
    }

    var cap = capture.Capturer.open(app.allocator, .{
        .backend = .gdi,
        .always_frames = true,
    }) catch |err| {
        w.print("экран не снялся: {s}", .{errors.explain(err)}) catch {};
        return null;
    };
    defer cap.deinit();

    const screen = cap.frameSize();
    const area = source.resolve(src, screen) catch |err| {
        w.print("{s}", .{errors.explain(err)}) catch {};
        return null;
    };
    _ = cap.focus(area);
    const frame = (cap.next(500) catch null) orelse {
        w.print("экран не отдал кадр за полсекунды", .{}) catch {};
        return null;
    };
    defer cap.release();

    const png_bytes = png.fromBgra(app.allocator, frame.pixels, frame.width, frame.height, frame.stride) catch |err| {
        w.print("png не собрался: {s}", .{@errorName(err)}) catch {};
        return null;
    };
    defer app.allocator.free(png_bytes);

    const path = blk: {
        if (req.path) |given| {
            const n = @min(given.len, out_path.len);
            @memcpy(out_path[0..n], given[0..n]);
            break :blk out_path[0..n];
        }
        var name_buf: [128]u8 = undefined;
        const name = recorder.buildName(&name_buf, "snimok-%d-%t.png", recorder.DateTime.now(), app.counter) catch {
            w.print("имя снимка не собралось", .{}) catch {};
            return null;
        };
        const dir = if (app.prefs.dir().len > 0) app.prefs.dir() else app.out_dir;
        break :blk std.fmt.bufPrint(out_path, "{s}\\{s}", .{ dir, name }) catch {
            w.print("путь снимка не собрался", .{}) catch {};
            return null;
        };
    };

    var threaded: std.Io.Threaded = .init(app.allocator, .{});
    defer threaded.deinit();
    const io = threaded.io();
    var file = std.Io.Dir.cwd().createFile(io, path, .{}) catch |err| {
        w.print("снимок не записался в {s}: {s}", .{ path, @errorName(err) }) catch {};
        return null;
    };
    defer file.close(io);
    var buf: [64 * 1024]u8 = undefined;
    var fw = file.writer(io, &buf);
    fw.interface.writeAll(png_bytes) catch {
        w.print("снимок не дописался в {s}", .{path}) catch {};
        return null;
    };
    fw.interface.flush() catch {};
    w.print("{d}x{d}, {d} КБ, ", .{ frame.width, frame.height, png_bytes.len / 1024 }) catch {};
    return path;
}

/// Все настройки словами (#108) — те же, что в окне «Настройки».
///
/// Словами, а не полями JSON: ответ инструмента читает модель, и связная
/// строка ей понятнее, чем набор ключей. Порядок — как в окне, чтобы
/// человек, который смотрит на оба, видел одно и то же.
fn writeSettings(w: *std.Io.Writer) void {
    const p = &app.prefs;
    w.print("папка записей: {s}\n", .{if (p.dir().len > 0) p.dir() else app.out_dir}) catch {};
    w.print("имя файла: {s}\n", .{p.nameTemplate()}) catch {};
    w.print("кадров в секунду: {d}\n", .{app.settings.fps}) catch {};
    w.print("качество: {s}\n", .{app.settings.preset.label()}) catch {};
    w.print("сервер MCP: {s}:{d}, при запуске {s}\n", .{
        p.listenAddress(),
        p.port,
        if (p.serve_at_start) "поднимается" else "не поднимается",
    }) catch {};
    app.mic_count = devices.list(&app.mic_list).len;
    w.print("микрофон: {s}\n", .{devices.nameFor(app.mic_list[0..app.mic_count], p.micDevice())}) catch {};
    w.print("область за курсором: {s}\n", .{if (p.follow_cursor) "да" else "нет"}) catch {};
    w.print("разгон: {s}\n", .{if (p.boost()) "включён" else "выключен"}) catch {};
    w.print("язык окон: {s}\n", .{p.language.code()}) catch {};
    w.print("обвести область и писать: {s}\n", .{if (p.areaKey().len > 0) p.areaKey() else "не задано"}) catch {};
    w.print("курсор из слоя в редакторе: {s}\n", .{if (p.cursorLayer()) "да" else "нет"}) catch {};
    w.print("волна движения в редакторе: {s}\n", .{if (p.motion_wave) "да" else "нет"}) catch {};
    w.print("хранение: {s}\n", .{if (paths.currentMode() == .portable) "рядом с программой (portable)" else "в профиле"}) catch {};
    w.print("настройки лежат: {s}\n", .{app.home}) catch {};
}

/// Поменять настройки по просьбе (#108) и сохранить их в файл.
///
/// Тем же путём, что и окно настроек: те же поля, тот же `save`, та же
/// перерегистрация сочетания. Второй путь к тем же настройкам разошёлся бы
/// с первым в первый же месяц.
///
/// Возвращает `false`, если что-то не принято; в `w` в любом случае лежит
/// рассказ о том, что изменилось и что нет.
fn applySettings(want: mcp.SettingsSet, w: *std.Io.Writer) bool {
    var ok = true;
    var changed: u32 = 0;
    if (want.dir) |dir| {
        app.prefs.setDir(dir);
        ensureDir(app.prefs.dir());
        w.print("папка записей: {s}\n", .{app.prefs.dir()}) catch {};
        changed += 1;
    }
    if (want.template) |text| {
        app.prefs.setTemplate(text);
        w.print("имя файла: {s}\n", .{app.prefs.nameTemplate()}) catch {};
        changed += 1;
    }
    if (want.fps) |n| {
        app.settings.fps = n;
        app.prefs.fps = n;
        // Списки в окне показывают то же, что и настройки: иначе человек
        // увидит «30», а писаться будет 60.
        showFps(n);
        w.print("кадров в секунду: {d}\n", .{n}) catch {};
        changed += 1;
    }
    if (want.quality) |q| {
        app.settings.preset = switch (q) {
            .text_ui => .text_ui,
            .video => .video,
            .max => .max,
        };
        showPreset(app.settings.preset);
        app.prefs.quality = switch (app.settings.preset) {
            .text_ui => 0,
            .video => 1,
            .max => 2,
        };
        w.print("качество: {s}\n", .{app.settings.preset.label()}) catch {};
        changed += 1;
    }
    if (want.address) |text| {
        if (app.prefs.setListenAddress(text)) {
            w.print("адрес сервера: {s} (сменится при следующем включении сервера)\n", .{app.prefs.listenAddress()}) catch {};
            changed += 1;
        } else {
            w.print("адрес «{s}» не принят: так не пишется адрес, на котором можно слушать\n", .{text}) catch {};
            ok = false;
        }
    }
    if (want.port) |n| {
        var num: [8]u8 = undefined;
        const text = std.fmt.bufPrint(&num, "{d}", .{n}) catch "";
        if (app.prefs.setPort(text)) {
            w.print("порт: {d} (сменится при следующем включении сервера)\n", .{app.prefs.port}) catch {};
            changed += 1;
        } else {
            w.print("порт {d} не принят\n", .{n}) catch {};
            ok = false;
        }
    }
    if (want.serve_at_start) |on| {
        app.prefs.serve_at_start = on;
        w.print("сервер при запуске: {s}\n", .{if (on) "поднимается" else "не поднимается"}) catch {};
        changed += 1;
    }
    if (want.microphone) |id| {
        app.mic_count = devices.list(&app.mic_list).len;
        if (id.len > 0 and devices.indexOf(app.mic_list[0..app.mic_count], id) == null) {
            w.print("микрофона с номером «{s}» нет; посмотрите list_microphones\n", .{id}) catch {};
            ok = false;
        } else {
            app.prefs.setMicDevice(id);
            app.microphone.useDevice(id);
            if (app.sound_on and app.microphone.isRunning()) {
                app.microphone.stop();
                app.microphone.start() catch {};
            }
            w.print("микрофон: {s}\n", .{devices.nameFor(app.mic_list[0..app.mic_count], id)}) catch {};
            changed += 1;
        }
    }
    if (want.follow) |on| {
        app.prefs.follow_cursor = on;
        w.print("область за курсором: {s}\n", .{if (on) "да" else "нет"}) catch {};
        changed += 1;
    }
    if (want.boost) |on| {
        app.prefs.boost_off = !on;
        w.print("разгон: {s}\n", .{if (on) "включён" else "выключен"}) catch {};
        changed += 1;
    }
    if (want.language) |code| {
        if (std.mem.eql(u8, code, "ru") or std.mem.eql(u8, code, "en")) {
            app.prefs.language = if (std.mem.eql(u8, code, "en")) .en else .ru;
            w.print("язык окон: {s} (сменится после перезапуска программы)\n", .{code}) catch {};
            changed += 1;
        } else {
            w.print("язык бывает ru или en\n", .{}) catch {};
            ok = false;
        }
    }
    if (want.area_key) |text| {
        if (app.prefs.setAreaKey(text)) {
            registerAreaHotkey(app.hwnd);
            w.print("обвести область и писать: {s}\n", .{app.prefs.areaKey()}) catch {};
            changed += 1;
        } else {
            const why = if (hotkey_mod.parse(text)) |_| "" else |err| hotkey_mod.explain(err);
            w.print("сочетание не принято: {s}\n", .{why}) catch {};
            ok = false;
        }
    }
    if (want.cursor_layer) |on| {
        app.prefs.cursor_layer_off = !on;
        w.print("курсор из слоя в редакторе: {s}\n", .{if (on) "да" else "нет"}) catch {};
        changed += 1;
    }
    if (want.motion_wave) |on| {
        app.prefs.motion_wave = on;
        announceMotion(on);
        w.print("волна движения в редакторе: {s}\n", .{if (on) "да" else "нет"}) catch {};
        changed += 1;
    }
    if (want.portable) |on| {
        // Сначала способ хранения: от него зависит, куда лягут настройки —
        // тот же порядок, что и в окне настроек.
        const mode: paths.Mode = if (on) .portable else .classic;
        if (mode != paths.currentMode()) {
            if (paths.setMode(mode)) {
                var home_buf: [paths.max_path]u8 = undefined;
                if (paths.base(&home_buf)) |dir| {
                    const n = @min(dir.len, home_store.len);
                    @memcpy(home_store[0..n], dir[0..n]);
                    app.home = home_store[0..n];
                } else |_| {}
                w.print("хранение: {s}\n", .{if (on) "рядом с программой" else "в профиле"}) catch {};
                changed += 1;
            } else {
                w.print("способ хранения не сменился: папка программы недоступна\n", .{}) catch {};
                ok = false;
            }
        }
    }

    if (changed == 0 and ok) {
        w.print("ничего не названо — ничего не изменилось\n", .{}) catch {};
        return true;
    }
    if (changed > 0 and !settings_mod.save(&app.prefs, app.home)) {
        w.print("НЕ СОХРАНИЛОСЬ: папка настроек недоступна\n", .{}) catch {};
        return false;
    }
    if (changed > 0) w.print("сохранено в {s}\n", .{app.home}) catch {};
    updateStatus();
    return ok;
}

/// Цвет надписи по имени (#107): имена те же, что в описании инструмента.
///
/// По имени, а не по номеру: номер цвета — наша внутренняя мелочь, и просить
/// «цвет 3» значит заставлять того, кто просит, знать наш порядок.
fn colourByName(name: []const u8) ?u8 {
    const names = [_][]const u8{ "yellow", "red", "orange", "green", "cyan", "blue", "violet", "grey" };
    for (names, 0..) |known, i| {
        if (std.mem.eql(u8, known, name)) return @intCast(i);
    }
    return null;
}

fn serveCall(call: *control.Call) void {
    var buf: [8 * 1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);

    switch (call.request) {
        .start => |req| {
            if (app.rec.isBusy()) {
                call.failed = true;
                call.say("запись уже идёт; сначала остановите её");
                return;
            }
            if (req.area) |text| {
                const rect = source.parseArea(text) orelse {
                    call.failed = true;
                    call.say("область задаётся четырьмя числами: x,y,ширина,высота");
                    return;
                };
                app.area = rect;
                app.window_handle = null;
                app.window_name_len = 0;
            } else if (req.window) |title| {
                const hwnd = source.findWindow(title) catch {
                    call.failed = true;
                    w.print("окно с заголовком «{s}» не найдено", .{title}) catch {};
                    call.say(w.buffered());
                    return;
                };
                _ = source.windowArea(hwnd) catch {
                    call.failed = true;
                    call.say("окно нашлось, но его размеры не читаются: возможно, оно свёрнуто");
                    return;
                };
                // Запоминаем само окно, а не его сегодняшний прямоугольник.
                // Прямоугольником область осталась бы стоять там, где окно
                // было в момент просьбы, — а в описании инструмента обещано,
                // что съёмка едет за окном.
                app.window_handle = hwnd;
                var name_buf: [512]u8 = undefined;
                const name = source.windowTitle(hwnd, &name_buf);
                const n = @min(name.len, app.window_name.len);
                @memcpy(app.window_name[0..n], name[0..n]);
                app.window_name_len = n;
                app.area = null;
            } else {
                app.area = null;
                app.window_handle = null;
                app.window_name_len = 0;
                if (req.monitor) |n| app.settings.monitor = n;
            }
            // Путь захвата — тоже на одну запись (WGC из ветки съёмки).
            //
            // Сначала разбираем и проверяем, и только потом кладём в окно:
            // первый заход присваивал сразу, и отвергнутая просьба «wgc без
            // окна» оставляла этот путь следующей записи — та не начиналась
            // вовсе. Поймано стендом остановки, который шёл следом.
            var want_backend: ?capture.Backend = null;
            if (req.backend) |name| {
                want_backend = if (std.mem.eql(u8, name, "auto"))
                    .auto
                else if (std.mem.eql(u8, name, "dxgi"))
                    .dxgi
                else if (std.mem.eql(u8, name, "gdi"))
                    .gdi
                else if (std.mem.eql(u8, name, "wgc"))
                    .wgc
                else {
                    call.failed = true;
                    call.say("путь захвата бывает auto, dxgi, gdi или wgc");
                    return;
                };
                if (want_backend == .wgc and req.window == null and app.window_handle == null) {
                    call.failed = true;
                    call.say("wgc снимает окно: назовите window");
                    return;
                }
            }
            app.once_backend = want_backend;
            // Всё это — на одну запись; настройки остаются, как выбрал человек.
            app.once_fps = req.fps;
            app.once_preset = if (req.quality) |q| switch (q) {
                .text_ui => .text_ui,
                .video => .video,
                .max => .max,
            } else null;
            app.once_bitrate = req.bitrate_kbps;
            app.once_gop = req.gop;
            app.once_clicks = req.clicks;
            // Имя и папка — на одну эту запись (#107).
            if (req.name) |name| {
                const n = @min(name.len, app.once_name.len);
                @memcpy(app.once_name[0..n], name[0..n]);
                app.once_name_len = n;
            }
            if (req.dir) |dir| {
                const n = @min(dir.len, app.once_dir.len);
                @memcpy(app.once_dir[0..n], dir[0..n]);
                app.once_dir_len = n;
            }
            // Курсор: в кадр или только в слой (#92) — та же галочка, что
            // у человека, чтобы окно и просьба не спорили.
            if (req.cursor) |cur| {
                const burn = cur == .burn;
                app.settings.cursor = burn;
                app.settings.clicks = burn;
                _ = c.SendMessageW(app.chk_cursor, c.BM_SETCHECK, if (burn) 1 else 0, 0);
            }
            app.sound_on = req.sound;
            _ = c.SendMessageW(app.chk_sound, c.BM_SETCHECK, if (req.sound) 1 else 0, 0);
            setGainEnabled(req.sound);
            app.system_on = req.system;
            _ = c.SendMessageW(app.chk_system, c.BM_SETCHECK, if (req.system) 1 else 0, 0);
            app.separate_on = req.separate;
            _ = c.SendMessageW(app.chk_separate, c.BM_SETCHECK, if (req.separate) 1 else 0, 0);
            app.follow_once = req.follow;

            startRecording();
            if (!app.rec.isBusy()) {
                call.failed = true;
                call.say("запись не началась; посмотрите строку состояния в окне");
                return;
            }
            // Срок ставим после начала: не началась — и срока нет.
            if (req.seconds) |sec| {
                app.stop_at_ns = win32.nowNs() + @as(u64, sec) * std.time.ns_per_s;
            }
            const p = app.rec.snapshot();
            var src_words: [400]u8 = undefined;
            w.print("запись пошла: {s}, {d} кадров в секунду, звук {s}", .{
                // Что пишем на самом деле, а не что записано в поле области:
                // при съёмке окна область пуста, и ответ «весь экран»
                // был бы прямой неправдой о том, что сейчас снимается.
                //
                // Свой буфер, а не `buf`: в `buf` пишет сам писатель, и текст
                // подписи затёрся бы прямо во время сборки строки.
                sourceWords(&src_words),
                app.recording_fps,
                if (req.sound) "пишется" else "выключен",
            }) catch {};
            _ = p;
            call.say(w.buffered());
        },
        .stop => {
            if (!app.rec.isBusy()) {
                call.failed = true;
                call.say("запись не идёт");
                return;
            }
            stopRecording();
            const p = app.rec.snapshot();
            const path = app.last_path[0..app.last_path_len];
            w.print("готово: {d} кадров, {d:.1} с, файл {s}", .{
                p.frames,
                @as(f64, @floatFromInt(p.elapsed_ns)) / @as(f64, std.time.ns_per_s),
                path,
            }) catch {};
            call.say(w.buffered());
        },
        .pause => |req| {
            if (!app.rec.isBusy()) {
                call.failed = true;
                call.say("запись не идёт");
                return;
            }
            // Без параметра — переключить, как кнопка; с параметром — назвать
            // состояние: «поставь на паузу» дважды не должно её снять.
            const want = req.on orelse !app.rec.pauseWanted();
            app.rec.setPause(want);
            updateStatus();
            call.say(if (want)
                "пауза: время паузы в файл не попадёт"
            else
                "продолжаем запись");
        },
        .note => |req| {
            if (!app.rec.isBusy()) {
                call.failed = true;
                call.say("надпись кладётся в слой событий во время записи, а запись не идёт");
                return;
            }
            var words: []const u8 = "";
            var colour: u8 = 0;
            if (req.template) |n| {
                if (n == 0 or n > annotations.templates.len) {
                    call.failed = true;
                    call.say("шаблон бывает 1 — «Внимание», 2 — «Шаг», 3 — «Ошибка»");
                    return;
                }
                const t = annotations.templates[n - 1];
                words = t.text;
                colour = @intFromEnum(t.colour);
            }
            if (req.text) |text| words = text;
            if (words.len == 0) {
                call.failed = true;
                call.say("нужны слова надписи или номер шаблона");
                return;
            }
            if (req.colour) |name| {
                colour = colourByName(name) orelse {
                    call.failed = true;
                    call.say("цвет бывает yellow, red, orange, green, cyan, blue, violet, grey");
                    return;
                };
            }
            const ms: u32 = if (req.seconds) |sec|
                @intFromFloat(std.math.clamp(sec * 1000.0, 200.0, 600_000.0))
            else
                3000;
            app.rec.noteWords(words, colour, ms);
            w.print("надпись «{s}» легла в слой событий на {d:.1} с", .{
                words[0..@min(words.len, 120)],
                @as(f64, @floatFromInt(ms)) / 1000.0,
            }) catch {};
            call.say(w.buffered());
        },
        .status => {
            const p = app.rec.snapshot();
            w.print("состояние: {s}, кадров {d}, {d:.1} с", .{
                p.state.label(),
                p.frames,
                @as(f64, @floatFromInt(p.elapsed_ns)) / @as(f64, std.time.ns_per_s),
            }) catch {};
            w.print(", курсор: {s}", .{if (app.settings.cursor) "в кадре и в слое событий" else "только в слое событий"}) catch {};
            if (p.state != .idle) {
                // То, что спрашивают у записи в работе: сколько потеряно,
                // каким путём снимаем, какой кадр и куда он пишется.
                w.print(", потерь {d}, путь {s}, кадр {d}x{d}, качество {s}, {d} кадр/с", .{
                    p.dropped,
                    p.backend.label(),
                    p.area.width,
                    p.area.height,
                    app.settings.preset.label(),
                    app.recording_fps,
                }) catch {};
                if (app.stop_at_ns != 0) {
                    const left = app.stop_at_ns -| win32.nowNs();
                    w.print(", остановится сама через {d:.1} с", .{
                        @as(f64, @floatFromInt(left)) / @as(f64, std.time.ns_per_s),
                    }) catch {};
                }
                w.print(", пишется в {s}", .{app.last_path[0..app.last_path_len]}) catch {};
            } else if (app.last_path_len > 0) {
                var side_buf: [1024]u8 = undefined;
                const side = events_mod.sidecarPath(&side_buf, app.last_path[0..app.last_path_len]);
                w.print(", последняя запись {s}, слой событий {s}", .{
                    app.last_path[0..app.last_path_len],
                    if (recent_mod.onDisk(side)) side else "не найден",
                }) catch {};
            }
            call.say(w.buffered());
        },
        .events => |ask| {
            if (app.last_path_len == 0) {
                call.failed = true;
                call.say("записи ещё не было: события брать неоткуда");
                return;
            }
            var side_buf: [1024]u8 = undefined;
            const side = events_mod.sidecarPath(&side_buf, app.last_path[0..app.last_path_len]);
            var threaded: std.Io.Threaded = .init(app.allocator, .{});
            defer threaded.deinit();
            const data = std.Io.Dir.cwd().readFileAlloc(threaded.io(), side, app.allocator, .limited(1 << 26)) catch {
                call.failed = true;
                var msg: [1200]u8 = undefined;
                call.say(std.fmt.bufPrint(&msg, "слой событий не читается: {s}", .{side}) catch "слой событий не читается");
                return;
            };
            defer app.allocator.free(data);
            var layer = events_mod.read(app.allocator, data) catch |err| {
                call.failed = true;
                var msg: [200]u8 = undefined;
                call.say(std.fmt.bufPrint(&msg, "слой событий испорчен: {s}", .{@errorName(err)}) catch "слой событий испорчен");
                return;
            };
            defer layer.deinit(app.allocator);
            const from_ns: u64 = @intFromFloat(@max(ask.from_s, 0) * @as(f64, std.time.ns_per_s));
            const to_ns: u64 = if (ask.to_s > 0) @intFromFloat(ask.to_s * @as(f64, std.time.ns_per_s)) else std.math.maxInt(u64);
            var shown: u32 = 0;
            var total: usize = 0;
            for (layer.list()) |e| {
                if (e.at_ns < from_ns or e.at_ns > to_ns) continue;
                total += 1;
                if (shown >= ask.limit) continue;
                shown += 1;
                const secs = @as(f64, @floatFromInt(e.at_ns)) / @as(f64, std.time.ns_per_s);
                switch (e.kind) {
                    .area => w.print("{d:.3} область {d},{d} {d}x{d}\n", .{ secs, e.x, e.y, e.w, e.h }) catch {},
                    .move => w.print("{d:.3} курсор {d},{d}\n", .{ secs, e.x, e.y }) catch {},
                    .down => w.print("{d:.3} нажата {c} в {d},{d}\n", .{ secs, e.button.letter(), e.x, e.y }) catch {},
                    .up => w.print("{d:.3} отпущена {c} в {d},{d}\n", .{ secs, e.button.letter(), e.x, e.y }) catch {},
                    .wheel => w.print("{d:.3} колесо {d} в {d},{d}\n", .{ secs, e.w, e.x, e.y }) catch {},
                    .key => w.print("{d:.3} клавиша {d}\n", .{ secs, e.w }) catch {},
                    .focus => w.print("{d:.3} окно «{s}»\n", .{ secs, e.text() }) catch {},
                    .text => w.print("{d:.3} надпись «{s}» в {d},{d} на {d} мс\n", .{ secs, e.text(), e.x, e.y, e.w }) catch {},
                }
            }
            w.print("событий {d}, показано {d}; файл {s}", .{ total, shown, side }) catch {};
            call.say(w.buffered());
        },
        .monitors => {
            const list = source.listMonitors(app.allocator) catch {
                call.failed = true;
                call.say("список мониторов не читается");
                return;
            };
            defer app.allocator.free(list);
            for (list, 0..) |m, i| {
                w.print("{d}: {d}x{d} в точке ({d},{d}){s}\n", .{
                    i,
                    m.area.width,
                    m.area.height,
                    m.area.x,
                    m.area.y,
                    if (m.primary) " — основной" else "",
                }) catch break;
            }
            call.say(w.buffered());
        },
        .windows => {
            // Тот же список, что показывает кнопка «Выбрать окно…» и команда
            // `zigrec windows`. Три разных списка окон в одной программе
            // разошлись бы на первой же правке правила «какое показывать».
            var seen: [source.max_windows]source.WindowInfo = undefined;
            const list = source.listWindows(&seen);
            for (list) |it| {
                // Положение тоже пишем: по нему видно, на каком мониторе
                // окно и не уехало ли оно за край.
                w.print("{d}x{d} в точке ({d},{d})  {s}\n", .{
                    it.area.width,
                    it.area.height,
                    it.area.x,
                    it.area.y,
                    it.name(),
                }) catch break;
            }
            if (list.len == 0) call.say("видимых окон не нашлось") else call.say(w.buffered());
        },
        .shot => |req| {
            var path_buf: [std.fs.max_path_bytes]u8 = undefined;
            const made = takeShot(req, &path_buf, &w);
            if (made) |path| {
                w.print("снимок: {s}\n", .{path}) catch {};
                call.say(w.buffered());
            } else {
                call.failed = true;
                call.say(w.buffered());
            }
        },
        .project => |ask| {
            const path = ask.path orelse app.last_path[0..app.last_path_len];
            if (path.len == 0) {
                call.failed = true;
                call.say("нечего смотреть: ни пути, ни последней записи");
                return;
            }
            if (!describeProject(path, &w)) call.failed = true;
            call.say(w.buffered());
        },
        .project_edit => |req| {
            editProject(req, &w, call);
        },
        .mark => |req| {
            editMarks(req, &w, call);
        },
        .annotate => |req| {
            editAnnotations(req, &w, call);
        },
        .export_mp4 => |req| {
            const path = req.path orelse app.last_path[0..app.last_path_len];
            if (path.len == 0) {
                call.failed = true;
                call.say("нечего экспортировать: ни пути, ни последней записи");
                return;
            }
            const out = req.out orelse {
                call.failed = true;
                call.say("нужен out — куда положить mp4");
                return;
            };
            job.from_ns = if (req.from) |sec| @intFromFloat(@max(sec, 0) * @as(f64, std.time.ns_per_s)) else 0;
            job.to_ns = if (req.to) |sec| @intFromFloat(@max(sec, 0) * @as(f64, std.time.ns_per_s)) else 0;
            job.burn = req.burn orelse false;
            job.start(.export_mp4, path, out) catch {
                call.failed = true;
                call.say("другое дело ещё идёт; спросите job_status");
                return;
            };
            w.print("экспорт пошёл: {s} → {s}. Спросите job_status", .{ path, out }) catch {};
            call.say(w.buffered());
        },
        .mixdown => |req| {
            const path = req.path orelse app.last_path[0..app.last_path_len];
            if (path.len == 0) {
                call.failed = true;
                call.say("нечего сводить: ни пути, ни последней записи");
                return;
            }
            const out = req.out orelse {
                call.failed = true;
                call.say("нужен out — куда положить wav");
                return;
            };
            job.from_ns = 0;
            job.to_ns = 0;
            job.burn = false;
            job.start(.mixdown, path, out) catch {
                call.failed = true;
                call.say("другое дело ещё идёт; спросите job_status");
                return;
            };
            w.print("сведение пошло: {s} → {s}. Спросите job_status", .{ path, out }) catch {};
            call.say(w.buffered());
        },
        .job => {
            if (job.kind == .none) {
                call.say("заданий ещё не было");
                return;
            }
            const what = switch (job.kind) {
                .export_mp4 => "экспорт",
                .mixdown => "сведение звука",
                .none => "",
            };
            if (job.busy()) {
                const went = @as(f64, @floatFromInt(win32.nowNs() -| job.started_ns)) / @as(f64, std.time.ns_per_s);
                w.print("{s} идёт {d:.1} с: {s} → {s}", .{ what, went, job.source(), job.target() }) catch {};
                call.say(w.buffered());
                return;
            }
            job.reap();
            const took = @as(f64, @floatFromInt(job.finished_ns.load(.monotonic) -| job.started_ns)) / @as(f64, std.time.ns_per_s);
            if (!job.ok.load(.monotonic)) call.failed = true;
            w.print("{s} за {d:.1} с: {s}", .{ what, took, job.said() }) catch {};
            call.say(w.buffered());
        },
        .recent => {
            const r = &app.recent;
            if (r.recorded.count == 0 and r.viewed.count == 0) {
                call.say("недавних записей ещё нет");
                return;
            }
            w.print("записано недавно ({d}):\n", .{r.recorded.count}) catch {};
            var i: usize = 0;
            while (i < r.recorded.count) : (i += 1) {
                const path = r.recorded.at(i);
                w.print("  {s}{s}\n", .{ path, if (recent_mod.onDisk(path)) "" else " — нет на месте" }) catch {};
            }
            if (r.viewed.count > 0) {
                w.print("открывалось в редакторе ({d}):\n", .{r.viewed.count}) catch {};
                i = 0;
                while (i < r.viewed.count) : (i += 1) {
                    const path = r.viewed.at(i);
                    w.print("  {s}{s}\n", .{ path, if (recent_mod.onDisk(path)) "" else " — нет на месте" }) catch {};
                }
            }
            call.say(w.buffered());
        },
        .media => |ask| {
            const path = ask.path orelse app.last_path[0..app.last_path_len];
            if (path.len == 0) {
                call.failed = true;
                call.say("нечего смотреть: ни пути, ни последней записи");
                return;
            }
            var threaded: std.Io.Threaded = .init(app.allocator, .{});
            defer threaded.deinit();
            const io = threaded.io();
            const info = media.read(io, app.allocator, path) catch |err| {
                call.failed = true;
                w.print("{s}: не читается ({s})", .{ path, @errorName(err) }) catch {};
                call.say(w.buffered());
                return;
            };
            w.print("{s}\n", .{path}) catch {};
            w.print("формат: {s}, длительность {d:.2} с\n", .{ info.format.label(), info.seconds() }) catch {};
            for (info.list()) |t| {
                w.print("  {s}: {s}", .{ t.kind.label(), t.codec }) catch {};
                if (t.width > 0) w.print(", {d}x{d}", .{ t.width, t.height }) catch {};
                if (t.sample_rate > 0) w.print(", {d} Гц, каналов {d}", .{ t.sample_rate, t.channels }) catch {};
                w.print(", {d:.2} с\n", .{t.seconds()}) catch {};
            }
            // Для mp4 главное — играется ли он с начала: это то, ради чего
            // мы двигаем moov, и это же первое, что ломается.
            var boxes: [64]mp4.Box = undefined;
            if (mp4.inspect(io, app.allocator, path, &boxes)) |layout| {
                w.print("быстрый старт: {s}, данных {d} байт\n", .{
                    if (layout.fastStart()) "да, moov впереди" else "нет, moov в конце",
                    layout.mdat_size,
                }) catch {};
            } else |_| {}
            var side_buf: [1024]u8 = undefined;
            const side = events_mod.sidecarPath(&side_buf, path);
            w.print("слой событий: {s}\n", .{if (recent_mod.onDisk(side)) side else "нет"}) catch {};
            call.say(w.buffered());
        },
        .open => |ask| {
            const path = ask.path orelse app.last_path[0..app.last_path_len];
            if (path.len == 0) {
                call.failed = true;
                call.say("нечего открывать: ни пути, ни последней записи");
                return;
            }
            if (!recent_mod.onDisk(path)) {
                call.failed = true;
                w.print("файла нет на месте: {s}", .{path}) catch {};
                call.say(w.buffered());
                return;
            }
            openEditorWith(path);
            w.print("открываю в редакторе: {s}", .{path}) catch {};
            call.say(w.buffered());
        },
        .settings_get => {
            writeSettings(&w);
            call.say(w.buffered());
        },
        .settings_set => |want| {
            if (applySettings(want, &w)) {
                call.say(w.buffered());
            } else {
                call.failed = true;
                call.say(w.buffered());
            }
        },
        .mics => {
            app.mic_count = devices.list(&app.mic_list).len;
            const chosen = app.prefs.micDevice();
            w.print("микрофонов: {d}\n", .{app.mic_count}) catch {};
            w.print("(пусто) — по умолчанию, как в Windows{s}\n", .{if (chosen.len == 0) " ← выбран" else ""}) catch {};
            for (app.mic_list[0..app.mic_count]) |*d| {
                w.print("{s} — {s}{s}\n", .{
                    d.deviceId(),
                    d.deviceName(),
                    if (std.mem.eql(u8, d.deviceId(), chosen)) " ← выбран" else "",
                }) catch {};
            }
            call.say(w.buffered());
        },
        .probe => {
            // Проба идёт пять секунд и живёт на такте окна: начинаем её и
            // отвечаем сразу. Второй вызов расскажет, как она идёт, третий —
            // чем кончилась. Ждать её в потоке окна нельзя (#102).
            if (app.rec.isBusy()) {
                call.failed = true;
                call.say("во время записи проба недоступна");
                return;
            }
            if (!app.probe.busy() and app.probe.state != .done and app.probe.state != .failed) {
                startProbe(app.hwnd);
                if (app.probe.state == .failed) {
                    call.failed = true;
                    var why: [256]u8 = undefined;
                    call.say(app.probe.status(&why, win32.nowNs()));
                    return;
                }
                call.say("проба пошла: говорите пять секунд, потом услышите себя. Спросите ещё раз — расскажу, чем кончилось");
                return;
            }
            var text: [256]u8 = undefined;
            const said = app.probe.status(&text, win32.nowNs());
            call.say(if (said.len > 0) said else "проба ещё не начиналась");
        },
        else => {
            call.failed = true;
            call.say("эту просьбу окно не исполняет");
        },
    }
}

/// Подпись области для ответа. Пишет в конец того же буфера, чтобы не
/// заводить второй.
fn areaText(buf: []u8, area: Rect) []const u8 {
    const tail = buf[buf.len / 2 ..];
    return lang.print(tail, "область {d}x{d}", .{ area.width, area.height }) catch lang.t("область");
}

/// Осциллограф микрофона: настоящая форма сигнала, а не полоска уровня.
///
/// По полоске видно только «громко или тихо». По волне видно, говорит человек
/// или в микрофон дует ветер, и сразу заметно, что вход выбран не тот:
/// прямая линия вместо волны.
fn drawWave(hwnd: c.HWND, dc: c.HDC) void {
    const box = waveRect();
    const w = box.right - box.left;
    const h = box.bottom - box.top;

    // Тёмное поле: волна на нём видна лучше, чем на сером фоне окна.
    var rc = box;
    const back = c.CreateSolidBrush(if (app.sound_on) @as(c.COLORREF, 0x00201810) else @as(c.COLORREF, 0x00E8E8E8));
    _ = c.FillRect(dc, &rc, back);
    _ = c.DeleteObject(back);

    _ = c.SetBkMode(dc, c.TRANSPARENT);
    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);

    if (!app.sound_on) {
        _ = c.SetTextColor(dc, 0x00808080);
        drawTextIn(dc, box, lang.t("звук выключен"));
        return;
    }

    if (app.microphone.failure) |err| {
        _ = c.SetTextColor(dc, 0x004040D0);
        drawTextIn(dc, box, errors.short(err));
        return;
    }

    switch (app.wave_view) {
        .wave => {},
        .spectrogram => {
            drawSpectrogram(dc, box, w, h);
            drawViewName(dc, box);
            return;
        },
        .envelope => {
            drawEnvelope(dc, box, w, h);
            drawViewName(dc, box);
            return;
        },
    }

    // Средняя линия.
    const mid = box.top + @divTrunc(h, 2);
    var axis = c.RECT{ .left = box.left, .top = mid, .right = box.right, .bottom = mid + 1 };
    const axis_brush = c.CreateSolidBrush(0x00404040);
    _ = c.FillRect(dc, &axis, axis_brush);
    _ = c.DeleteObject(axis_brush);

    var samples: [380]f32 = undefined;
    const count: usize = @intCast(@min(w, @as(i32, @intCast(samples.len))));
    app.microphone.ring.snapshot(samples[0..count]);

    const pen = c.CreatePen(c.PS_SOLID, 2, 0x0040D040);
    const old_pen = c.SelectObject(dc, pen);
    defer {
        _ = c.SelectObject(dc, old_pen);
        _ = c.DeleteObject(pen);
    }

    const half: f32 = @floatFromInt(@divTrunc(h, 2) - 6);
    const factor = gain.factorFor(app.gain_pos);
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const x = box.left + @as(i32, @intCast(i));
        const y = mid - @as(i32, @intFromFloat(gain.scaled(samples[i], factor) * half));
        if (i == 0) {
            _ = c.MoveToEx(dc, x, y, null);
        } else {
            _ = c.LineTo(dc, x, y);
        }
    }

    const level = app.microphone.ring.level();
    var text: [128]u8 = undefined;
    const note = if (level.isClipping())
        lang.t("  ПЕРЕГРУЗ")
    else if (level.isSilent())
        lang.t("  тишина")
    else
        "";
    // Число — настоящее: ползунок растягивает картинку, а не вход. Если бы
    // усиление попадало сюда, прибор врал бы: волна большая, запись тихая.
    const line = lang.print(&text, "{d:.0} дБ{s}", .{ level.dbfs(), note }) catch "";
    _ = c.SetTextColor(dc, if (level.isClipping()) @as(c.COLORREF, 0x004040F0) else @as(c.COLORREF, 0x0060D060));
    const label_rc = c.RECT{ .left = box.left + 6, .top = box.top + 4, .right = box.right - 6, .bottom = box.top + 22 };
    drawTextInRect(dc, label_rc, line);

    // Раз картинка растянута — это должно быть видно на самой картинке,
    // иначе через минуту непонятно, отчего волна такая большая.
    if (app.gain_pos > 0) {
        var gain_buf: [16]u8 = undefined;
        const gain_text = gain.label(app.gain_pos, &gain_buf);
        _ = c.SetTextColor(dc, if (gain.pictureClipped(level.peak, factor)) @as(c.COLORREF, 0x0030A0D0) else @as(c.COLORREF, 0x00909090));
        const gain_rc = c.RECT{ .left = box.right - 60, .top = box.top + 4, .right = box.right - 6, .bottom = box.top + 22 };
        drawTextRight(dc, gain_rc, gain_text);
    }
    _ = hwnd;
}

/// Спектрограмма: время слева направо, частота снизу вверх, яркость — сила.
///
/// Снизу низкие частоты, как на любой спектрограмме: так её читают везде,
/// и переворачивать её «по-своему» значило бы заставлять человека
/// переучиваться ради одной программы.
fn drawSpectrogram(dc: c.HDC, box: c.RECT, w: i32, h: i32) void {
    var samples: [4096]f32 = undefined;
    app.microphone.ring.snapshot(&samples);

    const cols: usize = 48;
    var grid: [cols][spectrum.bands]f32 = undefined;
    // Частоту спрашиваем у устройства; ноль — значит оно ещё не открылось,
    // и лучше посчитать по обычным сорока восьми килогерцам, чем делить
    // на ноль и нарисовать пустоту.
    const rate: u32 = if (app.microphone.sample_rate > 0) app.microphone.sample_rate else 48_000;
    spectrum.spectrogramIn(app.spec, &samples, rate, &grid);

    const cell_w = @max(@divTrunc(w, @as(i32, cols)), 1);
    const cell_h = @max(@divTrunc(h, @as(i32, spectrum.bands)), 1);
    const factor = gain.factorFor(app.gain_pos);

    for (grid, 0..) |col, ci| {
        const x = box.left + @as(i32, @intCast(ci)) * cell_w;
        for (col, 0..) |value, bi| {
            // Снизу вверх: нулевая полоса — самая низкая частота.
            const y = box.bottom - @as(i32, @intCast(bi + 1)) * cell_h;
            const loud = @min(value * factor * 4.0, 1.0);
            if (loud <= 0.03) continue;
            // Тихое — тёмно-зелёное, громкое — жёлтое: так видно и слабый
            // след, и сильный, а одним цветом слабый пропал бы вовсе.
            //
            // Порядок байтов в COLORREF — 0x00BBGGRR: синий старший, красный
            // младший. Первый заход положил красное в синий байт, и вся
            // спектрограмма вышла ядовито-голубой.
            const g: u32 = @intFromFloat(70.0 + 185.0 * loud);
            const r: u32 = @intFromFloat(255.0 * loud * loud);
            const colour: c.COLORREF = (0x20 << 16) | (g << 8) | r;
            var cell = c.RECT{ .left = x, .top = y, .right = x + cell_w, .bottom = y + cell_h };
            const brush = c.CreateSolidBrush(colour);
            _ = c.FillRect(dc, &cell, brush);
            _ = c.DeleteObject(brush);
        }
    }
}

/// Огибающая: где громко, где тихо. Рисуется зеркально от средней линии —
/// так её показывают на дорожках редакторов, и глаз читает её как «форму
/// куска», а не как отдельные колебания.
fn drawEnvelope(dc: c.HDC, box: c.RECT, w: i32, h: i32) void {
    var samples: [4096]f32 = undefined;
    app.microphone.ring.snapshot(&samples);

    const room: usize = @intCast(@max(w, 1));
    const steps = @min(room, 380);
    var env: [380]f32 = undefined;
    spectrum.envelope(&samples, env[0..steps]);

    const mid = box.top + @divTrunc(h, 2);
    const half: f32 = @floatFromInt(@divTrunc(h, 2) - 4);
    const factor = gain.factorFor(app.gain_pos);

    const brush = c.CreateSolidBrush(0x0040D040);
    defer _ = c.DeleteObject(brush);
    for (env[0..steps], 0..) |value, i| {
        const x = box.left + @as(i32, @intCast(i * @as(usize, @intCast(w)) / steps));
        const up: i32 = @intFromFloat(@min(value * factor, 1.0) * half);
        // Полоска хотя бы в точку: иначе в тишине не видно даже линии, и
        // поле выглядит сломанным, а не тихим.
        var bar = c.RECT{ .left = x, .top = mid - up, .right = x + 2, .bottom = mid + up + 1 };
        _ = c.FillRect(dc, &bar, brush);
    }
}

/// Сказать, что выбрали ползунками: в герцах и в миллисекундах, а не
/// «положение 4» — числом человек понимает, что он меняет.
fn saySpec() void {
    var buf: [160]u8 = undefined;
    const rate: f32 = if (app.microphone.sample_rate > 0)
        @floatFromInt(app.microphone.sample_rate)
    else
        48_000;
    const ms = @as(f32, @floatFromInt(app.spec.windowLen())) * 1000.0 / rate;
    setText(app.status, lang.print(&buf, "спектрограмма: окно {d:.0} мс, до {d:.0} Гц", .{ ms, app.spec.highHz() }) catch lang.t("спектрограмма"));
}

/// Название взгляда на языке окна.
///
/// Разбором по ветвям, а не `lang.t(view.label())`: перевод ищется на
/// сборке и требует строку, известную тогда же, — иначе пары просто не
/// попадут в словарь, и проверка «нет перевода» промолчит.
fn viewName(view: spectrum.View) []const u8 {
    return switch (view) {
        .wave => lang.t("осциллограмма"),
        .spectrogram => lang.t("спектрограмма"),
        .envelope => lang.t("огибающая"),
    };
}

/// Подпись взгляда: без неё человек, переключивший вид, через минуту не
/// вспомнит, на что смотрит, — а три картинки похожи только цветом.
fn drawViewName(dc: c.HDC, box: c.RECT) void {
    _ = c.SetTextColor(dc, 0x0090C090);
    const rc = c.RECT{ .left = box.left + 6, .top = box.top + 4, .right = box.right - 6, .bottom = box.top + 22 };
    drawTextInRect(dc, rc, viewName(app.wave_view));
}

fn drawTextIn(dc: c.HDC, box: c.RECT, text: []const u8) void {
    const inner = c.RECT{ .left = box.left + 8, .top = box.top + 8, .right = box.right - 8, .bottom = box.bottom - 4 };
    drawTextInRect(dc, inner, text);
}

fn drawTextInRect(dc: c.HDC, rect: c.RECT, text: []const u8) void {
    var wide_buf: [512]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch return;
    var rc = rect;
    _ = c.DrawTextW(dc, &wide_buf, @intCast(n), &rc, c.DT_LEFT | c.DT_TOP | c.DT_WORDBREAK);
}

/// То же, но прижав текст к правому краю: подпись усиления стоит в углу поля,
/// и слева от неё — уровень, который может быть любой длины.
fn drawTextRight(dc: c.HDC, rect: c.RECT, text: []const u8) void {
    var wide_buf: [64]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch return;
    var rc = rect;
    _ = c.DrawTextW(dc, &wide_buf, @intCast(n), &rc, c.DT_RIGHT | c.DT_TOP | c.DT_SINGLELINE);
}

fn addTray(hwnd: c.HWND) void {
    var nid = std.mem.zeroes(c.NOTIFYICONDATAW);
    nid.cbSize = @sizeOf(c.NOTIFYICONDATAW);
    nid.hWnd = hwnd;
    nid.uID = 1;
    nid.uFlags = c.NIF_ICON | c.NIF_MESSAGE | c.NIF_TIP;
    nid.uCallbackMessage = wm_tray;
    setAppIcon(&nid.hIcon);
    const tip = wide("Zig-Rec Studio");
    @memcpy(nid.szTip[0..tip.len], tip);
    app.tray_added = c.Shell_NotifyIconW(c.NIM_ADD, &nid) != 0;
}

fn removeTray(hwnd: c.HWND) void {
    if (!app.tray_added) return;
    var nid = std.mem.zeroes(c.NOTIFYICONDATAW);
    nid.cbSize = @sizeOf(c.NOTIFYICONDATAW);
    nid.hWnd = hwnd;
    nid.uID = 1;
    _ = c.Shell_NotifyIconW(c.NIM_DELETE, &nid);
    app.tray_added = false;
}

fn wndProc(hwnd: c.HWND, msg: c.UINT, wp: c.WPARAM, lp: c.LPARAM) callconv(.winapi) c.LRESULT {
    switch (msg) {
        c.WM_CREATE => {
            app.hwnd = hwnd;
            grew_w = 0;
            grew_h = 0;
            app.status = c.CreateWindowExW(
                0,
                wide("STATIC"),
                lang.tw("готов"),
                c.WS_CHILD | c.WS_VISIBLE,
                14,
                14,
                480,
                40,
                hwnd,
                null,
                @ptrCast(c.GetModuleHandleW(null)),
                null,
            );
            app.btn_record = button(hwnd, "Записать экран", id_record, 14, 66, 166, 32, c.BS_OWNERDRAW);
            app.btn_area_rec = button(hwnd, "Записать область", id_area_rec, 186, 66, 212, 32, c.BS_OWNERDRAW);
            app.btn_pause = button(hwnd, "Пауза", id_pause, 404, 66, 106, 32, c.BS_OWNERDRAW);

            // Что снимаем — одним рядом: экран целиком, кусок экрана,
            // одно окно. Это один выбор, и разводить его по разным местам
            // окна значит заставлять человека искать, где он сделан.
            _ = button(hwnd, "Выбрать область…", id_area, 14, 106, 176, 30, 0);
            _ = button(hwnd, "Весь экран", id_full, 198, 106, 122, 30, 0);
            _ = button(hwnd, "Выбрать окно…", id_window, 328, 106, 182, 30, c.BS_OWNERDRAW);
            app.chk_sound = button(hwnd, "Звук", id_sound, 14, 232, 90, 24, c.BS_AUTOCHECKBOX);
            app.chk_cursor = button(hwnd, "Курсор и клики", id_cursor, 120, 232, 150, 24, c.BS_AUTOCHECKBOX);
            // Системный звук — рядом со «Звуком»: это тот же выбор, что писать,
            // и разводить его по разным местам окна незачем.
            app.chk_system = button(hwnd, "Звук из колонок", id_system_sound, 272, 232, 152, 24, c.BS_AUTOCHECKBOX);
            // «Врозь» — рядом: это про те же два источника. Коротко, потому
            // что места в ряду осталось на одно слово, и оно понятно рядом
            // с двумя галочками звука.
            app.chk_separate = button(hwnd, "врозь", id_separate, 428, 232, 84, 24, c.BS_AUTOCHECKBOX);
            // Галочка не должна врать: пока звук слышно, но в файл он не идёт.
            app.lbl_gain = label(hwnd, "Усиление", 14, 328, 90, 20);
            app.slider_gain = gainSlider(hwnd, 106, 322, 320, 30);
            // Ползунки спектрограммы стоят там же, где ползунок усиления:
            // в этом режиме усиление всё равно растягивает картинку, а
            // настраивают тут именно её. Показываются по режиму.
            app.sl_detail = stepSlider(hwnd, id_spec_detail, 106, 322, 150, 30, 6, 3);
            app.sl_top = stepSlider(hwnd, id_spec_top, 270, 322, 156, 30, 5, 3);
            _ = c.ShowWindow(app.sl_detail, c.SW_HIDE);
            _ = c.ShowWindow(app.sl_top, c.SW_HIDE);
            app.lbl_sound_note = label(hwnd, "с галочкой звук идёт и в индикатор, и в файл", 14, 362, 496, 20);

            // Уголок: точка, надпись, кнопка «пуск/стоп» и «?». Про сервер
            // смотрят раз в день — целый ряд посреди окна он не заслужил.
            // Микрофон: какой брать и как он звучит (#22). Ряд свой:
            // «Звук» — про то, писать ли, а это — про то, чем.
            app.lbl_mic = label(hwnd, "Микрофон", 14, 404, 90, 20);
            app.cb_mic = combo(hwnd, id_mic, 106, 400, 300, 240);
            app.btn_probe = button(hwnd, "Проба 5 с", id_probe, 414, 399, 92, 26, 0);
            fillMicList();

            app.btn_server = button(hwnd, "▶", id_server, 446, 432, 28, 24, 0);
            _ = button(hwnd, "?", id_server_help, 478, 432, 28, 24, 0);
            _ = button(hwnd, "Редактор дорожек…", id_editor, 14, 470, 190, 30, 0);

            // Кружок с камеры (#196). Два ряда: «что и откуда» и «как
            // выглядит». Камера — не звук: её видно в готовом файле, поэтому
            // рядом с выбором стоят размер и угол, а не спрятаны в настройки.
            app.chk_cam = button(hwnd, "Кружок с камеры", id_cam, 14, 506, 150, 24, c.BS_AUTOCHECKBOX);
            app.cb_cam = combo(hwnd, id_cam_dev, 170, 502, 240, 200);
            app.cb_cam_corner = combo(hwnd, id_cam_corner, 416, 502, 94, 200);
            addItem(app.cb_cam_corner, lang.t("правый нижний"));
            addItem(app.cb_cam_corner, lang.t("левый нижний"));
            addItem(app.cb_cam_corner, lang.t("правый верхний"));
            addItem(app.cb_cam_corner, lang.t("левый верхний"));
            app.lbl_cam_size = label(hwnd, "Размер", 14, 538, 52, 20);
            app.sl_cam_size = rangeSlider(hwnd, id_cam_size, 70, 532, 140, 30, 5, bubble.max_size_pct);
            app.lbl_cam_pct = label(hwnd, "", 216, 538, 40, 20);
            app.chk_cam_mirror = button(hwnd, "Зеркало", id_cam_mirror, 258, 536, 90, 24, c.BS_AUTOCHECKBOX);
            app.cb_cam_res = combo(hwnd, id_cam_res, 354, 530, 162, 200);
            // Превью — на экране, поверх всех окон: по нему видно и место,
            // и размер, и лицо. Галочка нужна, чтобы убрать его, не выключая
            // камеру в самой записи.
            app.chk_cam_preview = button(hwnd, "Черновик кадра", id_cam_preview, 14, 562, 156, 24, c.BS_AUTOCHECKBOX);
            app.lbl_cam_hint = label(hwnd, "кружок можно таскать мышью", 176, 566, 338, 20);
            fillCamList();
            fillCamResList();
            _ = c.SendMessageW(app.chk_cam, c.BM_SETCHECK, @intFromBool(app.prefs.cam_on), 0);
            _ = c.SendMessageW(app.cb_cam_corner, c.CB_SETCURSEL, @intCast(cornerIndex(app.prefs.cam_corner)), 0);
            _ = c.SendMessageW(app.sl_cam_size, tbm_setpos, 1, app.prefs.cam_size);
            showCamSize();
            _ = c.SendMessageW(app.chk_cam_mirror, c.BM_SETCHECK, @intFromBool(app.prefs.cam_mirror), 0);
            _ = c.SendMessageW(app.chk_cam_preview, c.BM_SETCHECK, @intFromBool(app.prefs.cam_preview), 0);
            // Позиция числом: точки кадра или проценты. Кому-то нужно
            // «ровно 1180» , кому-то «63 %» — пусть будет и то и другое.
            app.lbl_cam_pos = label(hwnd, "Позиция", 14, 596, 58, 20);
            app.ed_cam_x = smallEdit(hwnd, id_cam_x, 76, 592, 52);
            app.ed_cam_y = smallEdit(hwnd, id_cam_y, 132, 592, 52);
            app.cb_cam_unit = combo(hwnd, id_cam_unit, 188, 590, 86, 200);
            addItem(app.cb_cam_unit, "px");
            addItem(app.cb_cam_unit, "%");
            _ = c.SendMessageW(app.cb_cam_unit, c.CB_SETCURSEL, 1, 0);
            showCamPos();

            // Принимаем файлы, брошенные мышью из проводника.
            c.DragAcceptFiles(hwnd, 1);
            // SS_NOTIFY: обычная надпись глотает щелчки, а по этой щёлкают,
            // чтобы попасть в настройки адреса (#82). Номер надписи едет
            // в параметре меню — та же ловушка выравнивания, что и везде,
            // поэтому создаём через `button`, которая её уже обходит.
            app.lbl_server = c.CreateWindowExW(
                0,
                wide("STATIC"),
                wide(""),
                c.WS_CHILD | c.WS_VISIBLE | c.SS_NOTIFY,
                34,
                436,
                corner_label_w,
                20,
                hwnd,
                null,
                @ptrCast(c.GetModuleHandleW(null)),
                null,
            );
            // GWLP_ID = -12: номер ставим после создания, как у кнопок.
            _ = c.SetWindowLongPtrW(app.lbl_server, -12, id_server_addr);

            _ = label(hwnd, "Кадров/с", 14, 152, 90, 20);
            app.cb_fps = combo(hwnd, id_fps, 104, 148, 84, 200);
            for ([_][]const u8{ "15", "24", "30", "60", "120" }) |item| addItem(app.cb_fps, item);
            _ = c.SendMessageW(app.cb_fps, c.CB_SETCURSEL, 2, 0);
            showFps(app.settings.fps);

            _ = label(hwnd, "Качество", 206, 152, 90, 20);
            app.cb_preset = combo(hwnd, id_preset, 296, 148, 130, 200);
            inline for ([_][]const u8{ "текст", "видео", "максимум" }) |item| addItem(app.cb_preset, lang.t(item));
            _ = c.SendMessageW(app.cb_preset, c.CB_SETCURSEL, 0, 0);
            showPreset(app.settings.preset);

            app.btn_open = button(hwnd, "Открыть запись", id_open, 378, 190, 132, 30, 0);
            app.btn_edit = button(hwnd, "✏️ Редактировать", id_edit_last, 198, 190, 140, 30, 0);
            // Папка — рядом с «Открыть запись», но доступна ВСЕГДА, в отличие
            // от соседей: те ждут записи этого сеанса, а папка есть и до
            // первой записи — в неё как раз и ходят смотреть вчерашнее.
            app.btn_open_dir = button(hwnd, "📁", id_open_dir, 342, 190, 32, 30, 0);
            // Имя файла уступило место кнопке: длинное имя обрежется, путь есть в «Недавних».
            app.lbl_file = label(hwnd, "", 14, 196, 180, 22);
            _ = c.SendMessageW(app.chk_cursor, c.BM_SETCHECK, 1, 0);
            _ = c.EnableWindow(app.btn_pause, 0);
            _ = c.EnableWindow(app.btn_open, 0);
            _ = c.EnableWindow(app.btn_edit, 0);
            adoptLastRecording();

            for ([_]c.HWND{ app.status, app.btn_record, app.btn_pause, app.btn_open, app.btn_edit, app.chk_cursor, app.cb_fps, app.cb_preset, app.lbl_file, app.chk_sound, app.chk_system, app.chk_separate, app.lbl_sound_note, app.lbl_gain, app.btn_server, app.lbl_server, app.cb_mic, app.btn_probe, app.chk_cam, app.cb_cam, app.cb_cam_corner, app.lbl_cam_pct, app.chk_cam_mirror, app.cb_cam_res }) |h| applyFont(h);
            setGainEnabled(false);
            for ([_]c_int{ id_area, id_full, id_window, id_area_rec }) |id| applyFont(c.GetDlgItem(hwnd, id));

            buildMenu(hwnd);
            app.refresh_hz = screenRefresh();
            registerHotkeys(hwnd);
            addTray(hwnd);
            syncCamPreview();
            _ = c.SetTimer(hwnd, timer_tick, 200, null);
            return 0;
        },
        c.WM_COMMAND => {
            const id = wp & 0xFFFF;
            switch (id) {
                id_record => if (app.rec.isBusy()) stopRecording() else startRecording(),
                id_pause => togglePause(),
                id_open => openLastFile(),
                id_open_dir => openOutDir(),
                id_fmt_free => chooseFormat(.{}),
                id_fmt_mobile0...id_fmt_mobile0 + aspect.phone_ratios.len - 1 => {
                    const sc = recordScreen();
                    var phone: [aspect.phone_ratios.len]aspect.Choice = undefined;
                    const pn = aspect.phoneSizes(sc.width, sc.height, &phone);
                    const at: usize = @intCast(id - id_fmt_mobile0);
                    if (at < pn) chooseFormat(phone[at]);
                },
                id_fmt_size0...id_fmt_size0 + aspect.sizes.len - 1 => {
                    chooseFormat(aspect.sizes[@intCast(id - id_fmt_size0)]);
                },
                id_fmt_ratio_row => {
                    // Пункт один, соотношений четыре: какое выбрали, знает
                    // только положение курсора в момент нажатия.
                    //
                    // А если выбрали с клавиатуры (стрелки и Enter), курсор
                    // над строкой не стоит вовсе. Тогда берём первое —
                    // 16:9: это самое частое соотношение, и молчаливый
                    // выбор «какой-нибудь» был бы хуже понятного.
                    var at: c.POINT = undefined;
                    const known = c.GetCursorPos(&at) != 0 and
                        at.x >= ratio_row_x and at.x < ratio_row_x + ratio_row_w and
                        at.y >= ratio_row_y and at.y < ratio_row_y + ratio_row_h;
                    const cell = if (known)
                        aspect.cellAt(at.x - ratio_row_x, ratio_row_w, aspect.ratios.len)
                    else
                        0;
                    chooseFormat(aspect.ratios[cell]);
                },
                id_fmt_screen0...id_fmt_screen0 + 2 => {
                    // Пересчитываем по экрану заново: между показом меню и
                    // выбором монитор мог смениться — это бывает с ноутбуком
                    // на столе и без стола.
                    const screen = recordScreen();
                    var own: [3]aspect.Choice = undefined;
                    const own_n = aspect.screenSizes(screen.width, screen.height, &own);
                    const at: usize = @intCast(id - id_fmt_screen0);
                    if (at < own_n) chooseFormat(own[at]);
                },
                id_fmt_ratio0...id_fmt_ratio0 + aspect.ratios.len - 1 => {
                    chooseFormat(aspect.ratios[@intCast(id - id_fmt_ratio0)]);
                },
                id_edit_last => editLastFile(),
                id_full => {
                    app.area = null;
                    app.window_handle = null;
                    updateStatus();
                },
                id_window => showWindowPicker(hwnd),
                id_window_base...id_window_base + source.max_windows - 1 => {},
                id_area => {
                    if (selectArea()) |r| {
                        app.window_handle = null;
                        app.area = r;
                        updateStatus();
                    }
                },
                id_area_rec => {
                    // Справа в кнопке — стрелка: там не «писать», а «выбрать
                    // формат». Проверяем до всего остального, иначе нажатие
                    // на стрелку начинало бы запись.
                    if (hitDropZone() and !app.rec.isBusy()) {
                        showFormatMenu(hwnd);
                        return 0;
                    }
                    // Два действия: нажали кнопку — обвели рамку — пошла запись.
                    if (app.rec.isBusy()) {
                        stopRecording();
                    } else if (selectArea()) |r| {
                        app.area = r;
                        startRecording();
                    }
                },
                id_fps => {
                    const sel = c.SendMessageW(app.cb_fps, c.CB_GETCURSEL, 0, 0);
                    app.settings.fps = switch (sel) {
                        0 => 15,
                        1 => 24,
                        3 => 60,
                        4 => 120,
                        else => 30,
                    };
                    // Выбранное помним между запусками (#108).
                    app.prefs.fps = app.settings.fps;
                    _ = settings_mod.save(&app.prefs, app.home);
                    updateStatus();
                },
                id_preset => {
                    const sel = c.SendMessageW(app.cb_preset, c.CB_GETCURSEL, 0, 0);
                    app.settings.preset = switch (sel) {
                        1 => .video,
                        2 => .max,
                        else => .text_ui,
                    };
                    // Выбранное помним между запусками (#108).
                    app.prefs.quality = @intCast(@max(sel, 0));
                    _ = settings_mod.save(&app.prefs, app.home);
                },
                id_mic => if ((wp >> 16) == c.CBN_SELCHANGE) onMicChosen(),
                id_cam => {
                    app.prefs.cam_on = c.SendMessageW(app.chk_cam, c.BM_GETCHECK, 0, 0) == 1;
                    _ = settings_mod.save(&app.prefs, app.home);
                    syncCamPreview();
                },
                id_cam_dev => if ((wp >> 16) == c.CBN_SELCHANGE) onCamChosen(),
                id_cam_corner => if ((wp >> 16) == c.CBN_SELCHANGE) onCamCornerChosen(),
                id_cam_res => if ((wp >> 16) == c.CBN_SELCHANGE) onCamResChosen(),
                id_cam_mirror => {
                    app.prefs.cam_mirror = c.SendMessageW(app.chk_cam_mirror, c.BM_GETCHECK, 0, 0) == 1;
                    _ = settings_mod.save(&app.prefs, app.home);
                    syncCamPreview();
                },
                id_cam_x, id_cam_y => if ((wp >> 16) == c.EN_CHANGE) applyCamPos(),
                id_cam_unit => if ((wp >> 16) == c.CBN_SELCHANGE) {
                    app.cam_px = c.SendMessageW(app.cb_cam_unit, c.CB_GETCURSEL, 0, 0) == 0;
                    showCamPos();
                },
                id_cam_preview => {
                    app.prefs.cam_preview = c.SendMessageW(app.chk_cam_preview, c.BM_GETCHECK, 0, 0) == 1;
                    _ = settings_mod.save(&app.prefs, app.home);
                    syncCamPreview();
                },
                id_probe => startProbe(hwnd),
                id_sound => {
                    app.sound_on = c.SendMessageW(app.chk_sound, c.BM_GETCHECK, 0, 0) != 0;
                    if (app.sound_on) {
                        app.microphone.start() catch {};
                        _ = c.SetTimer(hwnd, timer_wave, 80, null);
                    } else {
                        _ = c.KillTimer(hwnd, timer_wave);
                        app.microphone.stop();
                    }
                    setGainEnabled(app.sound_on);
                    showSpecSliders();
                    _ = c.InvalidateRect(hwnd, null, 1);
                },
                id_system_sound => {
                    app.system_on = c.SendMessageW(app.chk_system, c.BM_GETCHECK, 0, 0) != 0;
                },
                id_separate => {
                    app.separate_on = c.SendMessageW(app.chk_separate, c.BM_GETCHECK, 0, 0) != 0;
                },
                id_server => toggleServer(hwnd),
                id_server_help => showServerHelp(hwnd),
                id_server_addr => if (corner.addressClickable(cornerFacts())) showSettingsAt(hwnd, .listen),
                id_editor => openEditor(),
                id_menu_open_dir => openOutputDir(),
                id_recent_base...id_recent_base + recent_mod.max_items - 1 => {
                    openRecent(@intCast((wp & 0xFFFF) - id_recent_base));
                },
                id_menu_exit => quit(hwnd),
                id_menu_tray_now => {
                    _ = c.ShowWindow(hwnd, c.SW_HIDE);
                    setText(app.status, lang.t("ушли в трей: значок у часов, F9 работает"));
                },
                id_menu_tray_keep => {
                    app.prefs.keep_in_tray = !app.prefs.keep_in_tray;
                    // Сохраняем сразу: переключатель в меню — это
                    // настройка, и терять её при закрытии нельзя.
                    _ = settings_mod.save(&app.prefs, app.home);
                    rebuildMenu(hwnd);
                    setText(app.status, if (app.prefs.keep_in_tray)
                        lang.t("закрытие окна оставит программу в трее")
                    else
                        lang.t("закрытие окна завершает программу"));
                },
                id_menu_settings => showSettings(hwnd),
                id_menu_about => showAbout(hwnd),
                id_menu_grab_auto => {
                    app.prefs_backend = .auto;
                    rebuildMenu(hwnd);
                    setText(app.status, lang.t("захват: как получится"));
                },
                id_menu_grab_wgc => {
                    app.prefs_backend = .wgc;
                    rebuildMenu(hwnd);
                    setText(app.status, lang.t("захват: само окно (выберите окно кнопкой «Окно…»)"));
                },
                id_menu_lang_ru => chooseLanguage(.ru),
                id_menu_lang_en => chooseLanguage(.en),
                id_menu_boost => showBoost(hwnd),
                id_cursor => {
                    const checked = c.SendMessageW(app.chk_cursor, c.BM_GETCHECK, 0, 0) != 0;
                    app.settings.cursor = checked;
                    app.settings.clicks = checked;
                },
                else => {},
            }
            return 0;
        },
        c.WM_PAINT => {
            var ps: c.PAINTSTRUCT = undefined;
            const dc = c.BeginPaint(hwnd, &ps);
            paintWaveBuffered(hwnd, dc);
            drawServerLamp(dc);
            drawDropZone(dc);
            _ = c.EndPaint(hwnd, &ps);
            return 0;
        },
        control.wm_control => {
            const call: *control.Call = @ptrFromInt(@as(usize, @bitCast(lp)));
            serveCall(call);
            return 0;
        },
        c.WM_LBUTTONDOWN => {
            // Щелчок по полю звука меняет взгляд: волна → спектрограмма →
            // огибающая → снова волна (просьба владельца 28.09.2026).
            const x = @as(i16, @truncate(@as(i32, @intCast(lp & 0xFFFF))));
            const y = @as(i16, @truncate(@as(i32, @intCast((lp >> 16) & 0xFFFF))));
            const box = waveRect();
            if (x >= box.left and x < box.right and y >= box.top and y < box.bottom) {
                app.wave_view = app.wave_view.next();
                showSpecSliders();
                var rc = box;
                _ = c.InvalidateRect(hwnd, &rc, 0);
                var say: [96]u8 = undefined;
                setText(app.status, lang.print(&say, "звук: {s}", .{viewName(app.wave_view)}) catch lang.t("звук"));
            }
            return 0;
        },
        c.WM_HSCROLL => {
            // Ползунок один, поэтому разбирать отправителя незачем.
            // Ползунков теперь три, и разбирать отправителя приходится:
            // усиление растягивает картинку, а два других меняют саму
            // спектрограмму.
            const from: usize = @bitCast(lp);
            if (from == @intFromPtr(app.sl_cam_size)) {
                onCamSizeMoved();
            } else if (from == @intFromPtr(app.sl_detail) or from == @intFromPtr(app.sl_top)) {
                readSpecSliders();
                saySpec();
            } else if (app.slider_gain != null) {
                const pos = c.SendMessageW(app.slider_gain, tbm_getpos, 0, 0);
                app.gain_pos = @intCast(std.math.clamp(pos, 0, gain.max_pos));
            }
            var box = waveRect();
            _ = c.InvalidateRect(hwnd, &box, 0);
            return 0;
        },
        c.WM_MEASUREITEM => {
            const item: *c.MEASUREITEMSTRUCT = @ptrFromInt(@as(usize, @bitCast(lp)));
            // Меню спрашивает размер только у своих пунктов: у кнопок он
            // свой. Строка соотношений — единственный такой пункт.
            if (item.CtlType == c.ODT_MENU) measureRatioRow(item);
            return 1;
        },
        c.WM_DRAWITEM => {
            const item: *c.DRAWITEMSTRUCT = @ptrFromInt(@as(usize, @bitCast(lp)));
            if (item.CtlType == c.ODT_MENU) {
                drawRatioRow(item);
                return 1;
            }
            // Кнопок, которые рисуем сами, уже несколько: у каждой свой
            // значок, и валить их в одну отрисовку значит считать чужие
            // отступы в чужой функции.
            if (item.CtlID == id_window) drawWindowButton(item) else drawRecordButton(item);
            return 1;
        },
        c.WM_CTLCOLORSTATIC => {
            // Синим — только надпись-ссылку, и только пока по ней есть куда
            // щёлкнуть. Остальные надписи остаются как были.
            //
            // Дескрипторы сравниваем числами, а не указателями: HWND и HDC
            // из wParam/lParam не выровнены, и `@ptrFromInt` на них падает —
            // восьмая встреча с этой ловушкой в проекте. Первый заход здесь
            // ронял окно на первой же перерисовке.
            const which: usize = @bitCast(lp);
            if (which == @intFromPtr(app.lbl_server) and corner.addressClickable(cornerFacts())) {
                const dc: usize = @bitCast(wp);
                _ = setTextColorRaw(dc, 0x00B06000);
                _ = setBkColorRaw(dc, c.GetSysColor(c.COLOR_BTNFACE));
                return @intCast(@intFromPtr(c.GetSysColorBrush(c.COLOR_BTNFACE)));
            }
        },
        c.WM_SETCURSOR => {
            // Рука над адресом: иначе о том, что по нему можно щёлкнуть,
            // никто не догадается.
            const under: usize = @bitCast(wp);
            if (under == @intFromPtr(app.lbl_server) and corner.addressClickable(cornerFacts())) {
                var cursor: ?*anyopaque = null;
                setSystemCursor(&cursor, 32649);
                _ = setCursorRaw(cursor);
                return 1;
            }
        },
        c.WM_HOTKEY => {
            switch (wp) {
                hotkey_record => if (app.rec.isBusy()) stopRecording() else startRecording(),
                hotkey_pause => togglePause(),
                hotkey_area => areaKeyPressed(),
                hotkey_template_base, hotkey_template_base + 1, hotkey_template_base + 2 => {
                    const index: usize = @intCast(wp - hotkey_template_base);
                    if (app.rec.isBusy()) {
                        app.rec.noteTemplate(index);
                        var note: [96]u8 = undefined;
                        setText(app.status, lang.print(&note, "аннотация «{s}» — в слой записи", .{annotations.templates[index].text}) catch lang.t("аннотация в слой"));
                    } else {
                        setText(app.status, lang.t("шаблоны аннотаций (Ctrl+Alt+1..3) кладутся в слой только во время записи"));
                    }
                },
                else => {},
            }
            return 0;
        },
        c.WM_TIMER => {
            // Курсор ходит по строке соотношений: подсвечиваем ту ячейку,
            // над которой он сейчас. Меню само об этом не расскажет.
            if (wp == timer_ratio_hot) {
                var at: c.POINT = undefined;
                const inside = c.GetCursorPos(&at) != 0 and
                    at.x >= ratio_row_x and at.x < ratio_row_x + ratio_row_w and
                    at.y >= ratio_row_y and at.y < ratio_row_y + ratio_row_h;
                const now_cell: usize = if (inside)
                    aspect.cellAt(at.x - ratio_row_x, ratio_row_w, aspect.ratios.len)
                else
                    no_cell;
                if (now_cell != ratio_hot) {
                    ratio_hot = now_cell;
                    // Просим перерисовать саму строку — и только её.
                    if (ratio_menu_hwnd) |menu_hwnd| {
                        var box = ratio_row_in_menu;
                        _ = c.InvalidateRect(menu_hwnd, &box, 0);
                    }
                }
                return 0;
            }
            // Запись с назначенным сроком (#107): время вышло — останавливаем
            // сама, как будто нажали «Стоп».
            if (app.stop_at_ns != 0 and app.rec.isBusy() and win32.nowNs() >= app.stop_at_ns) {
                app.stop_at_ns = 0;
                stopRecording();
                updateStatus();
                return 0;
            }
            if (wp == timer_probe) {
                onProbeTick(hwnd);
                return 0;
            }
            if (wp == timer_wave) {
                var box = waveRect();
                _ = c.InvalidateRect(hwnd, &box, 0);
                return 0;
            }
            if (wp == timer_frame) {
                frame_overlay.animate();
                syncLiveBubble();
                app.pulse = rec_dot.pulseFromAlpha(frame_overlay.currentAlpha());
                _ = c.InvalidateRect(app.btn_record, null, 0);
                _ = c.InvalidateRect(app.btn_area_rec, null, 0);
                _ = c.InvalidateRect(app.btn_pause, null, 0);
                return 0;
            }
            updateStatus();
            refreshServerRow(hwnd);
            // Запись могла кончиться сама (ошибка, конец времени) — рамку убираем.
            if (frame_overlay.isShown() and !app.rec.isBusy()) {
                _ = c.KillTimer(hwnd, timer_frame);
                frame_overlay.hide();
            }
            return 0;
        },
        wm_probe_played => {
            onProbePlayed(hwnd);
            return 0;
        },
        remote_win.wm_remote => {
            switch (@as(remote_win.Press, @enumFromInt(wp))) {
                .stop => {
                    stopRecording();
                    updateStatus();
                },
                .pause => togglePause(),
                .web => {
                    // Только глаза: запись не меняется, круг в файле остаётся.
                    app.web_off = !app.web_off;
                    syncLiveBubble();
                },
            }
            return 0;
        },
        frame_overlay.wm_overlay_move => {
            // Рамку потянули мышью: переставляем область в новое место.
            placeArea(frame_overlay.pending_x, frame_overlay.pending_y);
            return 0;
        },
        wm_tray => {
            if (lp == c.WM_LBUTTONUP or lp == c.WM_LBUTTONDBLCLK) {
                if (c.IsWindowVisible(hwnd) != 0) {
                    _ = c.ShowWindow(hwnd, c.SW_HIDE);
                } else {
                    _ = c.ShowWindow(hwnd, c.SW_SHOW);
                    _ = c.SetForegroundWindow(hwnd);
                }
            }
            if (lp == c.WM_RBUTTONUP or lp == c.WM_CONTEXTMENU) showTrayMenu(hwnd);
            return 0;
        },
        wm_dropfiles => {
            onDrop(@bitCast(wp));
            return 0;
        },
        c.WM_KEYDOWN => {
            // Esc убирает окно в трей: запись продолжается, состояние видно
            // по подсказке значка. Закрыть насовсем — крестик или Alt+F4.
            if (wp == c.VK_ESCAPE) {
                // Пульт в кадре мешает записи — его Esc убирает первым:
                // окно спрятать можно и потом, а испорченный кадр не вернёшь.
                if (remote_win.inFrame()) {
                    remote_win.hide();
                    return 0;
                }
                _ = c.ShowWindow(hwnd, c.SW_HIDE);
                return 0;
            }
            return 0;
        },
        c.WM_SIZE => {
            if (wp == c.SIZE_MINIMIZED) {
                _ = c.ShowWindow(hwnd, c.SW_HIDE);
                return 0;
            }
            var rc: c.RECT = undefined;
            if (c.GetClientRect(hwnd, &rc) != 0) {
                grew_w = @max(rc.right - base_w, 0);
                grew_h = @max(rc.bottom - base_h, 0);
                layoutStretchy(hwnd);
                // Перекрасить сразу и вместе с детьми: пока тянут за край,
                // сообщений много, и отложенная перерисовка не успевает —
                // на экране остаётся каша из прошлых положений.
                _ = c.RedrawWindow(
                    hwnd,
                    null,
                    null,
                    c.RDW_ERASE | c.RDW_INVALIDATE | c.RDW_ALLCHILDREN | c.RDW_UPDATENOW,
                );
            }
            return 0;
        },
        c.WM_GETMINMAXINFO => {
            // Ниже обычного размера не пускаем: там подписи налезают друг
            // на друга, и это уже проверено стендом, а не догадка.
            const info: *c.MINMAXINFO = @ptrFromInt(@as(usize, @bitCast(lp)));
            var want = c.RECT{ .left = 0, .top = 0, .right = base_w, .bottom = base_h };
            _ = c.AdjustWindowRect(&want, main_style, 1);
            info.ptMinTrackSize.x = want.right - want.left;
            info.ptMinTrackSize.y = want.bottom - want.top;
            return 0;
        },
        c.WM_CLOSE => {
            // Закрыть просят, пока «Стоп» дописывает файл: закроемся после.
            if (app.stopping_now) {
                app.close_after_stop = true;
                return 0;
            }
            // «Оставаться в трее»: закрытие окна прячет его, а программа
            // живёт дальше — горячие клавиши работают, значок на месте.
            // Выйти по-настоящему можно из меню значка или File → Выход.
            if (app.prefs.keep_in_tray and !app.really_quit) {
                _ = c.ShowWindow(hwnd, c.SW_HIDE);
                setText(app.status, lang.t("ушли в трей: значок у часов, F9 работает"));
                return 0;
            }
            stopRecording();
            app.microphone.stop();
            removeTray(hwnd);
            _ = c.UnregisterHotKey(hwnd, hotkey_record);
            _ = c.UnregisterHotKey(hwnd, hotkey_pause);
            _ = c.UnregisterHotKey(hwnd, hotkey_area);
            _ = c.DestroyWindow(hwnd);
            return 0;
        },
        c.WM_DESTROY => {
            cam_preview.close();
            live_bubble.close();
            c.PostQuitMessage(0);
            return 0;
        },
        cam_preview.wm_moved => {
            // Кружок перетащили в черновике: доля от области — в настройки,
            // чтобы запись встала ровно там, где его оставили.
            app.prefs.cam_fx = cam_preview.moved_fx;
            app.prefs.cam_fy = cam_preview.moved_fy;
            _ = settings_mod.save(&app.prefs, app.home);
            showCamPos();
            return 0;
        },
        cam_preview.wm_closed => {
            // Окно черновика закрыли крестиком — значит, превью больше
            // не нужно. Галочку снимаем честно, а не держим включённой.
            app.prefs.cam_preview = false;
            _ = c.SendMessageW(app.chk_cam_preview, c.BM_SETCHECK, 0, 0);
            _ = settings_mod.save(&app.prefs, app.home);
            return 0;
        },
        cam_preview.wm_resized => {
            // Потянули за край круга: размер — в настройки и на ползунок,
            // чтобы оба места говорили одно и то же.
            app.prefs.cam_size = cam_preview.resized_pct;
            _ = c.SendMessageW(app.sl_cam_size, tbm_setpos, 1, app.prefs.cam_size);
            showCamSize();
            _ = settings_mod.save(&app.prefs, app.home);
            return 0;
        },
        else => {},
    }
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

// ------------------------------------------------------- выбор области рамкой

/// Размер области рядом с обводимым прямоугольником.
///
/// Человек видит, сколько именно точек он обвёл, ещё до того, как отпустит
/// мышь, — и не узнаёт об этом после записи. Числа те же, что уедут в файл:
/// ширина и высота уже приведены к правилу формата.
///
/// Рисуется поверх затемнения, поэтому под текстом своя подложка: на тёмном
/// экране без неё буквы теряются. Угол подбирается так, чтобы подпись не
/// вылезла за край рабочего стола.
fn drawSelectHint(dc: c.HDC, client: c.RECT, left: i32, bottom: i32, w: u32, h: u32) void {
    var buf: [32]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, "{d}×{d}", .{ w, h }) catch return;
    var wide_buf: [32]u16 = undefined;
    const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch return;

    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);

    var size: c.SIZE = std.mem.zeroes(c.SIZE);
    _ = c.GetTextExtentPoint32W(dc, @ptrCast(&wide_buf), @intCast(n), &size);
    const pad: i32 = 4;
    const box_w = size.cx + pad * 2;
    const box_h = size.cy + pad * 2;
    // Справа снизу от угла, где ведут мышь. Если там край экрана — прячем
    // подпись внутрь обведённого, но так, чтобы она не уехала за окно.
    var x = left + 8;
    var y = bottom + 8;
    if (x + box_w > client.right) x = client.right - box_w - 4;
    if (y + box_h > client.bottom) y = client.bottom - box_h - 4;
    if (x < client.left) x = client.left;
    if (y < client.top) y = client.top;

    const box = c.RECT{ .left = x, .top = y, .right = x + box_w, .bottom = y + box_h };
    const back = c.CreateSolidBrush(0x00101010);
    _ = c.FillRect(dc, &box, back);
    _ = c.DeleteObject(back);
    const edge = c.CreateSolidBrush(0x00FFFFFF);
    _ = c.FrameRect(dc, &box, edge);
    _ = c.DeleteObject(edge);

    _ = c.SetBkMode(dc, c.TRANSPARENT);
    _ = c.SetTextColor(dc, 0x00FFFFFF);
    _ = c.TextOutW(dc, x + pad, y + pad, @ptrCast(&wide_buf), @intCast(n));
}

const Selector = struct {
    var start_x: i32 = 0;
    var start_y: i32 = 0;
    var cur_x: i32 = 0;
    var cur_y: i32 = 0;
    var dragging: bool = false;
    var done: bool = false;
    var cancelled: bool = false;
};

fn selectorProc(hwnd: c.HWND, msg: c.UINT, wp: c.WPARAM, lp: c.LPARAM) callconv(.winapi) c.LRESULT {
    switch (msg) {
        c.WM_LBUTTONDOWN => {
            Selector.dragging = true;
            Selector.start_x = @as(i16, @truncate(@as(i32, @intCast(lp & 0xFFFF))));
            Selector.start_y = @as(i16, @truncate(@as(i32, @intCast((lp >> 16) & 0xFFFF))));
            Selector.cur_x = Selector.start_x;
            Selector.cur_y = Selector.start_y;
            return 0;
        },
        c.WM_MOUSEMOVE => {
            if (!Selector.dragging) return 0;
            Selector.cur_x = @as(i16, @truncate(@as(i32, @intCast(lp & 0xFFFF))));
            Selector.cur_y = @as(i16, @truncate(@as(i32, @intCast((lp >> 16) & 0xFFFF))));
            _ = c.InvalidateRect(hwnd, null, 1);
            return 0;
        },
        c.WM_LBUTTONUP => {
            Selector.dragging = false;
            Selector.done = true;
            _ = c.DestroyWindow(hwnd);
            return 0;
        },
        c.WM_KEYDOWN => {
            if (wp == c.VK_ESCAPE) {
                Selector.cancelled = true;
                _ = c.DestroyWindow(hwnd);
            }
            return 0;
        },
        c.WM_PAINT => {
            var ps: c.PAINTSTRUCT = undefined;
            const dc = c.BeginPaint(hwnd, &ps);
            // Затемнение: сплошная заливка, поверх которой лежит прозрачность окна.
            var full: c.RECT = undefined;
            _ = c.GetClientRect(hwnd, &full);
            const back = c.CreateSolidBrush(0x00000000);
            _ = c.FillRect(dc, &full, back);
            _ = c.DeleteObject(back);
            if (Selector.dragging) {
                // Рамку показываем уже по правилу формата, а не «как ведут
                // мышь». Иначе человек обводит одно, а получает другое, и
                // понимает это только после записи.
                const fit = aspect.apply(
                    Selector.start_x,
                    Selector.start_y,
                    Selector.cur_x,
                    Selector.cur_y,
                    app.frame_fmt,
                );
                var r = c.RECT{
                    .left = fit.x,
                    .top = fit.y,
                    .right = fit.x + @as(i32, @intCast(fit.w)),
                    .bottom = fit.y + @as(i32, @intCast(fit.h)),
                };
                const brush = c.CreateSolidBrush(0x00E0A040);
                _ = c.FrameRect(dc, &r, brush);
                _ = c.DeleteObject(brush);
                // Размер — справа от мыши, у того угла, за который тянут:
                // сразу видно, что получится, и не надо ждать записи.
                // В минимализме подписи нет (#193).
                if (app.prefs.sizeVisible()) drawSelectHint(dc, full, Selector.cur_x, Selector.cur_y, fit.w, fit.h);
            }
            _ = c.EndPaint(hwnd, &ps);
            return 0;
        },
        c.WM_DESTROY => {
            // Никакого PostQuitMessage: цикл рамки вложен в цикл главного окна,
            // и WM_QUIT завершил бы оба. Программа закрывалась сразу после
            // выбора области, не начав запись. Выход из вложенного цикла — по
            // флагам done и cancelled.
            return 0;
        },
        else => {},
    }
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

/// Где на экране оказалась строка соотношений и какой она ширины.
///
/// Запоминаем при рисовании: в момент выбора меню уже закрыто, и спросить
/// его не у кого — а знать надо, в какую ячейку ткнули.
/// Окно меню и ячейка под курсором.
///
/// Меню перерисовывает пункт, только когда мышь переходит НА него или
/// с него; движение ВНУТРИ пункта оно считает несобытием — и подсветка
/// оставалась на всей строке, что владелец и увидел. Значит, просить
/// перерисовку должны мы сами: пока меню открыто, тикает таймер, и он
/// сравнивает ячейку под курсором с прошлой.
var ratio_menu_hwnd: ?c.HWND = null;
var ratio_hot: usize = no_cell;
const no_cell: usize = 99;
/// Номер таймера, который следит за курсором, пока меню открыто.
const timer_ratio_hot: usize = 7;

/// Та же строка, но в точках окна меню: перерисовку просят в них.
var ratio_row_in_menu: c.RECT = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
var ratio_row_x: i32 = 0;
var ratio_row_y: i32 = 0;
var ratio_row_w: i32 = 260;
var ratio_row_h: i32 = 26;

/// Место строки соотношений наружу: стенд щёлкает по её ячейкам тем же
/// правилом, которым окно их рисует и разбирает.
pub fn ratioRowLeft() i32 {
    return ratio_row_x;
}
pub fn ratioRowTop() i32 {
    return ratio_row_y;
}
pub fn ratioRowWidth() i32 {
    return ratio_row_w;
}
pub fn ratioRowHeight() i32 {
    return ratio_row_h;
}

/// Сколько места просит строка соотношений.
fn measureRatioRow(item: *c.MEASUREITEMSTRUCT) void {
    const dc = c.CreateCompatibleDC(null);
    defer _ = c.DeleteDC(dc);
    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old);

    var widest: i32 = 0;
    var buf: [32]u8 = undefined;
    var wide_buf: [32]u16 = undefined;
    for (aspect.ratios) |r| {
        const text = r.label(&buf);
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch continue;
        var size: c.SIZE = std.mem.zeroes(c.SIZE);
        _ = c.GetTextExtentPoint32W(dc, @ptrCast(&wide_buf), @intCast(n), &size);
        if (size.cx > widest) widest = size.cx;
    }
    // Ячейка — самая широкая подпись плюс поля с обеих сторон.
    const cell = widest + 22;
    item.itemWidth = @intCast(cell * @as(i32, @intCast(aspect.ratios.len)));
    item.itemHeight = 26;
}

/// Нарисовать строку соотношений: «16:9 · 4:3 · 1:1 · 9:16».
fn drawRatioRow(item: *c.DRAWITEMSTRUCT) void {
    const dc = item.hDC;
    const rc = item.rcItem;
    // Место строки запоминаем В ЭКРАННЫХ точках.
    //
    // `rcItem` у пункта меню — в точках окна меню, а курсор в момент
    // нажатия мы спрашиваем в точках экрана. Первый заход сравнивал одно
    // с другим: проверка «курсор над строкой» не срабатывала никогда, и
    // выбиралось всегда первое соотношение, куда бы ни ткнули. Владелец
    // это и увидел.
    var on_screen = rc;
    if (c.WindowFromDC(dc)) |menu_hwnd| {
        _ = c.MapWindowPoints(menu_hwnd, null, @ptrCast(&on_screen), 2);
        // Запоминаем окно меню: по нему просим перерисовку строки, когда
        // курсор переходит из ячейки в ячейку.
        ratio_menu_hwnd = menu_hwnd;
        ratio_row_in_menu = rc;
    }
    ratio_row_x = on_screen.left;
    ratio_row_y = on_screen.top;
    ratio_row_w = on_screen.right - on_screen.left;
    ratio_row_h = on_screen.bottom - on_screen.top;

    // Фон всей строки — обычный; подсвечиваем только ячейку под курсором.
    var box = rc;
    const back = c.CreateSolidBrush(0x00FFFFFF);
    _ = c.FillRect(dc, &box, back);
    _ = c.DeleteObject(back);

    if (ratio_hot < aspect.ratios.len) {
        const cells_n = aspect.ratios.len;
        const hot_left = rc.left + aspect.cellLeft(ratio_hot, rc.right - rc.left, cells_n);
        const hot_right = rc.left + aspect.cellLeft(ratio_hot + 1, rc.right - rc.left, cells_n);
        var hot_box = c.RECT{ .left = hot_left, .top = rc.top + 1, .right = hot_right, .bottom = rc.bottom - 1 };
        const glow = c.CreateSolidBrush(0x00F0E0D0);
        _ = c.FillRect(dc, &hot_box, glow);
        _ = c.DeleteObject(glow);
    }

    _ = c.SetBkMode(dc, c.TRANSPARENT);
    const font = c.GetStockObject(c.DEFAULT_GUI_FONT);
    const old_font = c.SelectObject(dc, font);
    defer _ = c.SelectObject(dc, old_font);

    var buf: [32]u8 = undefined;
    var wide_buf: [32]u16 = undefined;
    const cells = aspect.ratios.len;
    for (aspect.ratios, 0..) |r, i| {
        const left = rc.left + aspect.cellLeft(i, ratio_row_w, cells);
        const right = rc.left + aspect.cellLeft(i + 1, ratio_row_w, cells);
        // Выбранное соотношение — своим цветом и подчёркнуто: галочки
        // слева на такой строке быть не может, а отметить выбор надо.
        const chosen = app.frame_fmt.same(r);
        _ = c.SetTextColor(dc, if (chosen) @as(c.COLORREF, 0x00C05000) else @as(c.COLORREF, 0x00202020));

        const text = r.label(&buf);
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch continue;
        var cell = c.RECT{ .left = left, .top = rc.top, .right = right, .bottom = rc.bottom };
        _ = c.DrawTextW(dc, @ptrCast(&wide_buf), @intCast(n), &cell, c.DT_CENTER | c.DT_VCENTER | c.DT_SINGLELINE);

        if (chosen) {
            var size: c.SIZE = std.mem.zeroes(c.SIZE);
            _ = c.GetTextExtentPoint32W(dc, @ptrCast(&wide_buf), @intCast(n), &size);
            const mid = @divTrunc(left + right, 2);
            var line = c.RECT{
                .left = mid - @divTrunc(size.cx, 2),
                .top = rc.bottom - 6,
                .right = mid + @divTrunc(size.cx, 2),
                .bottom = rc.bottom - 4,
            };
            const ink = c.CreateSolidBrush(0x00C05000);
            _ = c.FillRect(dc, &line, ink);
            _ = c.DeleteObject(ink);
        }

        // Разделительная точка между ячейками — та самая «·».
        if (i + 1 < cells) {
            const dot = c.CreateSolidBrush(0x00A0A0A0);
            var mark = c.RECT{ .left = right - 1, .top = @divTrunc(rc.top + rc.bottom, 2) - 1, .right = right + 1, .bottom = @divTrunc(rc.top + rc.bottom, 2) + 1 };
            _ = c.FillRect(dc, &mark, dot);
            _ = c.DeleteObject(dot);
        }
    }
}

/// Размер экрана, с которого будем писать.
///
/// Берём ОДИН монитор, а не весь рабочий стол: у владельца два монитора по
/// 3840×2160, и «экран целиком» по рабочему столу означало бы 7680×2160 —
/// кадр во всю пару, чего никто не просил. Это монитор источника: для области
/// справа — правый (#188), для всего экрана — выбранный. Монитора не нашли —
/// отвечаем рабочим столом: это хотя бы не ноль.
fn recordScreen() source.Rect {
    const list = source.listMonitors(app.allocator) catch return source.desktopArea();
    defer app.allocator.free(list);
    for (list) |m| {
        if (m.index == sourceMonitorIndex()) return m.area;
    }
    if (list.len > 0) return list[0].area;
    return source.desktopArea();
}

/// Показать меню формата под кнопкой.
///
/// Галочка стоит на выбранном: меню отвечает на вопрос «а что сейчас?» —
/// иначе, чтобы узнать формат, пришлось бы обводить и смотреть.
fn showFormatMenu(hwnd: c.HWND) void {
    const menu = c.CreatePopupMenu();
    defer _ = c.DestroyMenu(menu);

    const free_on: c.UINT = if (app.frame_fmt.mode == .free) c.MF_CHECKED else c.MF_UNCHECKED;
    _ = c.AppendMenuW(menu, @as(c.UINT, c.MF_STRING) | free_on, id_fmt_free, lang.tw("Свободно, как обведу"));
    _ = c.AppendMenuW(menu, c.MF_SEPARATOR, 0, null);

    // Экран, с которого пишем: от него и считаем «целиком, половина,
    // четверть». Список чисел ниже одинаков везде, а эти три пункта
    // работают на любой машине — ради них всё и затевалось.
    const screen = recordScreen();
    var own: [3]aspect.Choice = undefined;
    const own_n = aspect.screenSizes(screen.width, screen.height, &own);

    var buf: [32]u8 = undefined;
    var line: [96]u8 = undefined;
    var wide_buf: [128]u16 = undefined;
    for (own[0..own_n], 0..) |item, i| {
        const size = item.label(&buf);
        const what = switch (i) {
            0 => lang.t("экран целиком"),
            1 => lang.t("половина экрана"),
            else => lang.t("четверть экрана"),
        };
        const text = std.fmt.bufPrint(&line, "{s} — {s}", .{ what, size }) catch size;
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch continue;
        wide_buf[n] = 0;
        const on: c.UINT = if (app.frame_fmt.same(item)) c.MF_CHECKED else c.MF_UNCHECKED;
        _ = c.AppendMenuW(menu, @as(c.UINT, c.MF_STRING) | on, @intCast(id_fmt_screen0 + i), @ptrCast(&wide_buf));
    }
    if (own_n > 0) _ = c.AppendMenuW(menu, c.MF_SEPARATOR, 0, null);

    for (aspect.sizes, 0..) |item, i| {
        const size = item.label(&buf);
        // Не влезает на этот экран — пункт серый и говорит почему.
        // Прятать такие нельзя: человек искал бы «куда делся 1080p» и
        // думал, что программа его не умеет.
        const room = aspect.fits(item, screen.width, screen.height);
        const text = if (room)
            size
        else
            std.fmt.bufPrint(&line, "{s} — {s}", .{ size, lang.t("больше экрана") }) catch size;
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch continue;
        wide_buf[n] = 0;
        const on: c.UINT = if (app.frame_fmt.same(item)) c.MF_CHECKED else c.MF_UNCHECKED;
        const grey: c.UINT = if (room) 0 else c.MF_GRAYED;
        _ = c.AppendMenuW(menu, @as(c.UINT, c.MF_STRING) | on | grey, @intCast(id_fmt_size0 + i), @ptrCast(&wide_buf));
    }
    _ = c.AppendMenuW(menu, c.MF_SEPARATOR, 0, null);
    // Для телефона: вертикальные кадры отдельной секцией — их ищут
    // глазами, а не среди 16:9. Заголовок — неактивный пункт: меню
    // умеет только строки, а раздел должен быть назван.
    {
        const head = lang.t("Для телефона (вертикально)");
        const hn = std.unicode.utf8ToUtf16Le(&wide_buf, head) catch 0;
        wide_buf[hn] = 0;
        _ = c.AppendMenuW(menu, c.MF_STRING | c.MF_GRAYED, 0, @ptrCast(&wide_buf));
    }
    var phone: [aspect.phone_ratios.len]aspect.Choice = undefined;
    const phone_n = aspect.phoneSizes(screen.width, screen.height, &phone);
    for (phone[0..phone_n], 0..) |item, i| {
        const size = item.label(&buf);
        // Рядом с точками — соотношение: «606×1080 — 9:16» понятнее,
        // чем голые числа, которые надо делить в уме.
        const r = aspect.phone_ratios[i];
        const text = std.fmt.bufPrint(&line, "{s} — {d}:{d}", .{ size, r.w, r.h }) catch size;
        const n = std.unicode.utf8ToUtf16Le(&wide_buf, text) catch continue;
        wide_buf[n] = 0;
        const on: c.UINT = if (app.frame_fmt.same(item)) c.MF_CHECKED else c.MF_UNCHECKED;
        _ = c.AppendMenuW(menu, @as(c.UINT, c.MF_STRING) | on, @intCast(id_fmt_mobile0 + i), @ptrCast(&wide_buf));
    }
    _ = c.AppendMenuW(menu, c.MF_SEPARATOR, 0, null);
    // Соотношения — одной строкой: четыре пункта подряд, отличающиеся
    // двумя цифрами, читаются хуже, чем ряд, где их видно рядом и можно
    // сравнить глазом. Рисуем такой пункт сами: меню умеет только строки.
    _ = c.AppendMenuW(menu, c.MF_OWNERDRAW, id_fmt_ratio_row, @ptrFromInt(ratio_row_mark));

    // Под кнопкой, по её левому краю: меню должно выглядеть продолжением
    // кнопки, а не появляться под курсором посреди окна.
    var rc: c.RECT = undefined;
    _ = c.GetWindowRect(app.btn_area_rec, &rc);

    // Пока меню открыто, наш цикл сообщений не работает — но таймеры меню
    // пропускает к нам. Этим и следим за курсором.
    ratio_hot = no_cell;
    ratio_menu_hwnd = null;
    _ = c.SetTimer(hwnd, timer_ratio_hot, 60, null);
    _ = c.TrackPopupMenu(menu, c.TPM_LEFTALIGN | c.TPM_TOPALIGN, rc.left, rc.bottom, 0, hwnd, null);
    _ = c.KillTimer(hwnd, timer_ratio_hot);
    ratio_menu_hwnd = null;
}

/// Выбрали формат: запомнить и сказать словами.
fn chooseFormat(pick: aspect.Choice) void {
    app.frame_fmt = pick;
    showFormatOnButton();
    _ = c.InvalidateRect(app.btn_area_rec, null, 1);
    var buf: [32]u8 = undefined;
    var say: [160]u8 = undefined;
    const text = pick.label(&buf);
    setText(app.status, switch (pick.mode) {
        .free => lang.t("формат кадра: как обведу"),
        .fixed => lang.print(&say, "формат кадра: ровно {s}", .{text}) catch lang.t("формат кадра задан"),
        .ratio => lang.print(&say, "формат кадра: соотношение {s}", .{text}) catch lang.t("формат кадра задан"),
    });
}

/// Написать выбранный формат прямо на кнопке.
///
/// Не ради красоты: формат меняет то, что получится при обводке, и человек
/// должен видеть его ДО обводки, не открывая меню. «Свободно» не пишем —
/// это и есть обычное поведение, а лишнее слово на кнопке только шумит.
fn showFormatOnButton() void {
    var buf: [32]u8 = undefined;
    var line: [96]u8 = undefined;
    // С форматом подпись короче: «Область · 1920×1080». Полное «Записать
    // область» рядом с размером не влезает, а резать его многоточием —
    // это спрятать как раз то, ради чего формат и выбирали. Соседняя
    // «Пауза» стоит вплотную, и расширять кнопку некуда: первый заход
    // расширил — и молча заехал на неё.
    const base = if (app.frame_fmt.mode == .free)
        lang.t("Записать область")
    else
        lang.t("Область");
    const text = if (app.frame_fmt.mode == .free)
        base
    else
        std.fmt.bufPrint(&line, "{s} · {s}", .{ base, app.frame_fmt.label(&buf) }) catch base;
    setText(app.btn_area_rec, text);
}

/// Нажали по стрелке, а не по самой кнопке?
///
/// Спрашиваем положение курсора, а не подменяем оконную процедуру кнопки:
/// нажатие и приходит от того же курсора, и подмена процедуры ради одного
/// вопроса — лишняя деталь, которая переживёт свою надобность.
fn hitDropZone() bool {
    var pt: c.POINT = undefined;
    if (c.GetCursorPos(&pt) == 0) return false;
    var rc: c.RECT = undefined;
    if (c.GetWindowRect(app.btn_area_rec, &rc) == 0) return false;
    return pt.x >= rc.right - drop_w and pt.x <= rc.right and pt.y >= rc.top and pt.y <= rc.bottom;
}

/// Затемнить экран и дать обвести прямоугольник. `null` — если передумали.
fn selectArea() ?Rect {
    if (builtin.os.tag != .windows) return null;
    const hinst: c.HINSTANCE = @ptrCast(c.GetModuleHandleW(null));
    var wc = std.mem.zeroes(c.WNDCLASSEXW);
    wc.cbSize = @sizeOf(c.WNDCLASSEXW);
    wc.lpfnWndProc = selectorProc;
    wc.hInstance = hinst;
    wc.lpszClassName = wide("ZigRecSelect");
    // Фон не задаём: дескриптор системной кисти не обязан быть выровнен так,
    // как ждёт указатель в Zig, и @alignCast на нём падает. Затемнение рисуем
    // сами в WM_PAINT — заодно видно, что именно закрашивается.
    wc.hbrBackground = null;
    setSystemCursor(&wc.hCursor, idc_cross);
    _ = c.RegisterClassExW(&wc);
    defer _ = c.UnregisterClassW(wide("ZigRecSelect"), hinst);

    const d = source.desktopArea();
    Selector.done = false;
    Selector.cancelled = false;
    Selector.dragging = false;

    const overlay = c.CreateWindowExW(
        c.WS_EX_TOPMOST | c.WS_EX_LAYERED | c.WS_EX_TOOLWINDOW,
        wide("ZigRecSelect"),
        lang.tw("Обведите область, Esc — отмена"),
        c.WS_POPUP,
        d.x,
        d.y,
        @intCast(d.width),
        @intCast(d.height),
        null,
        null,
        hinst,
        null,
    ) orelse return null;
    // Полупрозрачное затемнение: видно, что под рамкой, но понятно, что идёт выбор.
    _ = c.SetLayeredWindowAttributes(overlay, 0, 90, c.LWA_ALPHA);
    _ = c.ShowWindow(overlay, c.SW_SHOW);
    _ = c.SetForegroundWindow(overlay);

    defer app.server.stop();

    var msg: c.MSG = undefined;
    while (c.GetMessageW(&msg, null, 0, 0) > 0) {
        _ = c.TranslateMessage(&msg);
        _ = c.DispatchMessageW(&msg);
        if (Selector.done or Selector.cancelled) break;
    }
    if (Selector.cancelled or !Selector.done) return null;

    // То же правило, что рисовало рамку: показанное и записанное обязаны
    // совпадать, а для этого их должен считать один и тот же код.
    const fit = aspect.apply(
        Selector.start_x,
        Selector.start_y,
        Selector.cur_x,
        Selector.cur_y,
        app.frame_fmt,
    );
    const r = Rect{
        .x = d.x + fit.x,
        .y = d.y + fit.y,
        .width = fit.w,
        .height = fit.h,
    };
    const even = r.evenSized();
    // Случайный щелчок без протягивания — это не выбор области.
    if (even.width < 16 or even.height < 16) return null;
    return even;
}

// ------------------------------------------------------------------- запуск

pub fn run(allocator: std.mem.Allocator) !void {
    return runWith(allocator, false);
}

/// `start_hidden` — начать сразу в трее: окно можно не открывать вовсе,
/// хватает значка и горячих клавиш.
pub fn runWith(allocator: std.mem.Allocator, start_hidden: bool) !void {
    return runFull(allocator, start_hidden, false);
}

/// `serve_at_once` — поднять сервер сразу, не дожидаясь нажатия кнопки.
///
/// Для человека сервер поднимается только кнопкой: программа, молча
/// открывающая порт, — не то, что стоит ставить на рабочую машину.
/// Ключ нужен самопроверке, которой некому нажимать кнопки.
pub fn runFull(allocator: std.mem.Allocator, start_hidden: bool, serve_at_once: bool) !void {
    return runInner(allocator, start_hidden, serve_at_once, null);
}

/// Построить окно, замерить раскладку и закрыть, не показывая.
///
/// Тот же путь, что и у настоящего запуска: те же кнопки, тот же порядок.
/// Мерить раскладку по отдельному, «почти такому же» окну значит мерить
/// не то, что видит человек.
pub fn checkLayout(allocator: std.mem.Allocator) !Layout {
    var out = Layout{};
    grow_for_check = 0;
    try runInner(allocator, true, false, &out);
    return out;
}

/// То же, но окно предварительно растянуто.
///
/// Растяжение — это перестановка двух десятков органов управления, и
/// забыть один из них легко: у владельца разросшееся поле звука легло
/// поверх уголка MCP и кнопок, и в окне оказалось три надписи «MCP off».
/// Здесь это ловится тем же способом, что и всё остальное, — замером.
pub fn checkLayoutGrown(allocator: std.mem.Allocator, grow: i32) !Layout {
    var out = Layout{};
    grow_for_check = grow;
    defer grow_for_check = 0;
    try runInner(allocator, true, false, &out);
    return out;
}

/// На сколько растянуть окно в стенде. Ноль — не растягивать.
var grow_for_check: i32 = 0;

/// Замерить окно НАСТРОЕК.
///
/// Раньше его никто не мерил, и новая галочка «оставаться в трее» легла
/// ровно поверх «Разгона» — заметить это можно было только глазами и
/// только открыв настройки. Окно собирается скрытым, меряется и
/// закрывается: показывать его стенду незачем.
pub fn checkSettingsLayout(allocator: std.mem.Allocator) !Layout {
    if (builtin.os.tag != .windows) return error.Unsupported;
    _ = c.SetProcessDPIAware();
    app = .{ .allocator = allocator, .rec = recorder.Recorder.init(allocator) };
    app.out_dir = try defaultDir(allocator);
    defer allocator.free(app.out_dir);
    var home_buf: [paths.max_path]u8 = undefined;
    app.home = paths.base(&home_buf) catch app.out_dir;

    createSettings(null);
    const hwnd = settings_win.hwnd orelse return error.WindowFailed;
    // Прятать не нужно: окно и так не показано человеку дольше мгновения,
    // а замер идёт по расположению, а не по видимости.
    const out = measureLayoutOf(hwnd, .no_wave);
    _ = c.DestroyWindow(hwnd);
    settings_win = .{};
    return out;
}

fn runInner(
    allocator: std.mem.Allocator,
    start_hidden: bool,
    serve_at_once: bool,
    report: ?*Layout,
) !void {
    if (builtin.os.tag != .windows) return error.Unsupported;
    _ = c.SetProcessDPIAware();

    hideOwnConsole();

    app = .{ .allocator = allocator, .rec = recorder.Recorder.init(allocator) };
    app.out_dir = try defaultDir(allocator);
    defer allocator.free(app.out_dir);

    // Где программа хранит своё — до всего остального: оттуда читаются
    // и настройки, и списки недавних.
    var home_buf: [paths.max_path]u8 = undefined;
    app.home = paths.base(&home_buf) catch app.out_dir;

    // Настройки читаем до создания окна: от них зависит и папка, и порт,
    // и то, поднимать ли сервер сразу.
    {
        var threaded: std.Io.Threaded = .init(allocator, .{});
        defer threaded.deinit();
        // Прежние выпуски клали настройки в папку записей. Если там они
        // есть, а на новом месте нет — читаем оттуда: человек не должен
        // обнаружить, что обновление стёрло его выбор.
        app.prefs = if (settings_mod.present(app.home))
            settings_mod.load(threaded.io(), allocator, app.home)
        else
            settings_mod.load(threaded.io(), allocator, app.out_dir);
        app.recent = recent_mod.load(threaded.io(), allocator, app.home);
    }
    // Язык — до первого окна: подписи берутся при сборке окон (#100).
    lang.adopt(app.prefs.language);
    // Кадры в секунду и качество — из настроек (#108): человек поставил
    // шестьдесят однажды, и следующий запуск не должен возвращать тридцать.
    app.settings.fps = app.prefs.framesPerSecond();
    app.settings.preset = switch (app.prefs.quality) {
        1 => .video,
        2 => .max,
        else => .text_ui,
    };

    const hinst: c.HINSTANCE = @ptrCast(c.GetModuleHandleW(null));
    var wc = std.mem.zeroes(c.WNDCLASSEXW);
    wc.cbSize = @sizeOf(c.WNDCLASSEXW);
    wc.lpfnWndProc = wndProc;
    wc.hInstance = hinst;
    wc.lpszClassName = wide("ZigRecMain");
    // Перерисовывать окно целиком при изменении размера.
    //
    // Без этого при перетаскивании края остаются следы: органы управления
    // переехали, а место, где они были, никто не закрасил — владелец
    // увидел смазанные подписи и двойные кнопки. Windows перерисовывает
    // только «новую» полосу окна, если её об этом не попросить.
    wc.style = c.CS_HREDRAW | c.CS_VREDRAW;
    wc.hbrBackground = @ptrFromInt(@as(usize, c.COLOR_BTNFACE) + 1);
    setSystemCursor(&wc.hCursor, idc_arrow);
    // Значок класса: он же стоит в заголовке окна и в списке задач.
    setAppIcon(&wc.hIcon);
    setAppIcon(&wc.hIconSm);
    // Класс мог быть зарегистрирован раньше: стенд открывает окно дважды —
    // обычное и растянутое. Повторная регистрация отвечает отказом с
    // причиной «класс уже есть», и это не беда, а ровно то, что нам нужно.
    if (c.RegisterClassExW(&wc) == 0 and c.GetLastError() != 1410) return error.WindowFailed;

    var title_buf: [128]u8 = undefined;
    const title = std.fmt.bufPrint(&title_buf, "Zig-Rec Studio v{s}", .{version.VERSION}) catch "Zig-Rec Studio";

    // Размер окна считаем от содержимого, а не подбираем на глаз. Рамка,
    // заголовок и полоса меню у разных версий Windows разной толщины,
    // и зашитое число однажды оказалось на девять точек меньше нужного:
    // нижняя кнопка уехала за край окна.
    var outer = c.RECT{ .left = 0, .top = 0, .right = client_w, .bottom = client_h };
    // Единица — «у окна есть полоса меню»: без неё окно выйдет ниже
    // ровно на её высоту.
    _ = c.AdjustWindowRectEx(&outer, main_style, 1, 0);
    var title_w: [128]u16 = undefined;
    const tn = try std.unicode.utf8ToUtf16Le(&title_w, title);
    title_w[tn] = 0;

    const hwnd = c.CreateWindowExW(
        0,
        wide("ZigRecMain"),
        @ptrCast(&title_w),
        main_style,
        c.CW_USEDEFAULT,
        c.CW_USEDEFAULT,
        outer.right - outer.left,
        outer.bottom - outer.top,
        null,
        null,
        hinst,
        null,
    ) orelse return error.WindowFailed;
    if (report) |r| {
        // Окно уже собрано: все кнопки созданы в WM_CREATE. Мерим и уходим,
        // не показывая его и не заводя цикл сообщений.
        if (grow_for_check > 0) {
            // Растягиваем так же, как это делает рука за край окна, и
            // даём окну переставить своё: WM_SIZE придёт от MoveWindow.
            var rc: c.RECT = undefined;
            _ = c.GetWindowRect(hwnd, &rc);
            _ = c.MoveWindow(
                hwnd,
                rc.left,
                rc.top,
                rc.right - rc.left + grow_for_check,
                rc.bottom - rc.top + grow_for_check,
                0,
            );
        }
        r.* = measureLayout(hwnd);
        _ = c.DestroyWindow(hwnd);
        return;
    }

    _ = c.ShowWindow(hwnd, if (start_hidden) c.SW_HIDE else c.SW_SHOW);
    _ = c.UpdateWindow(hwnd);
    // Сервер поднимается сам, только если человек это разрешил в настройках
    // или попросил ключом. Молча открывать порт программа не должна.
    if (serve_at_once or app.prefs.serve_at_start) toggleServer(hwnd);
    refreshServerRow(hwnd);

    var msg: c.MSG = undefined;
    while (c.GetMessageW(&msg, null, 0, 0) > 0) {
        // IsDialogMessage даёт Tab, стрелки и пробел по элементам: без него
        // окно управляется только мышью, а по стилю клавиатура наравне.
        if (c.IsDialogMessageW(hwnd, &msg) != 0) continue;
        _ = c.TranslateMessage(&msg);
        _ = c.DispatchMessageW(&msg);
    }
}

// ---------------------------------------------------------------- тесты

test "имя файла для окна берётся по шаблону с датой и временем" {
    var buf: [128]u8 = undefined;
    const stamp = recorder.DateTime{ .year = 2026, .month = 9, .day = 10, .hour = 1, .minute = 2, .second = 3 };
    const name = try recorder.buildName(&buf, "zigrec-%d-%t.mp4", stamp, 1);
    try std.testing.expectEqualStrings("zigrec-2026-09-10-01-02-03.mp4", name);
}

test "надпись не переписывается, когда текст не изменился" {
    // Проверяем на настоящем окне Windows, а не на пересказе правила: ошибиться
    // тут можно как раз на стыке с системой — в длине, в нуле на конце,
    // в усечении буфера. Именно из-за такой безусловной записи окно моргало
    // пять раз в секунду.
    if (builtin.os.tag != .windows) return error.SkipZigTest;

    const hwnd = c.CreateWindowExW(
        0,
        wide("STATIC"),
        wide(""),
        c.WS_POPUP,
        0,
        0,
        200,
        40,
        null,
        null,
        @ptrCast(c.GetModuleHandleW(null)),
        null,
    ) orelse return error.SkipZigTest;
    defer _ = c.DestroyWindow(hwnd);

    setText(hwnd, "готов · источник: весь экран");

    var same: [128]u16 = undefined;
    const n = try std.unicode.utf8ToUtf16Le(&same, "готов · источник: весь экран");
    try std.testing.expect(sameText(hwnd, same[0..n]));

    // Тот же текст — писать нечего.
    var other: [128]u16 = undefined;
    const m = try std.unicode.utf8ToUtf16Le(&other, "идёт запись  00:07");
    try std.testing.expect(!sameText(hwnd, other[0..m]));

    // Более короткий текст не должен «совпасть» с началом длинного.
    var prefix: [128]u16 = undefined;
    const k = try std.unicode.utf8ToUtf16Le(&prefix, "готов");
    try std.testing.expect(!sameText(hwnd, prefix[0..k]));

    // А после настоящей смены текста совпадение переезжает на новый.
    setText(hwnd, "идёт запись  00:07");
    try std.testing.expect(sameText(hwnd, other[0..m]));
    try std.testing.expect(!sameText(hwnd, same[0..n]));
}
