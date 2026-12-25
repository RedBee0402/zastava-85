extends Control
## Главный контроллер игры «Застава-85»: интерфейс, режимы, планирование и управление ходом суток.

var state: GameState
var map_view: MapView
var legend: LegendBar

# --- верхняя панель
var lbl_clock: Label
var lbl_phase: Label
var lbl_weather: Label
var lbl_rating: Label
var speed_box: HBoxContainer
var speed_btns: Dictionary = {}
var _speed_styles: Dictionary = {}

# --- каркас
var map_holder: Control
var alert_overlay: PanelContainer
var alert_overlay_box: VBoxContainer
var right_root: VBoxContainer
var right_header: VBoxContainer
var right_scroll: ScrollContainer
var right_content: VBoxContainer
var right_footer: VBoxContainer
var overlay_layer: Control
var overlay_center: CenterContainer
var overlay_panel: Control = null
var overlay_kind: String = ""

# --- состояние интерфейса
var current_view: String = "idle"      # planning / editor / execution / idle
var selected_plan_id: int = -1
var last_speed: int = 4
var editor: Dictionary = {}
var editor_ui: Dictionary = {}        # ссылки на элементы редактора (обновляются на месте, без пересборки)
var _scroll_restore_token: int = 0
var refresh_queued: bool = false
var refresh_timer: float = 0.0
var _reset_scroll: bool = true
var _alert_ov_sig: String = ""
var _exec_sig_last: String = ""
var _exec_log_count: int = -1
var _intro_active: bool = false
var _uitest_active: bool = false
var _uitest_time: float = 0.0
var _alert_sound_id: int = -1
var _last_autosave_t: float = 0.0
var _menu_note: String = ""

# --- мобильный режим (портретная раскладка: карта сверху, панель снизу)
var mobile: bool = false
var _move_armed: bool = false
var _safe_margin: MarginContainer = null
# --- прокрутка панелей пальцем (собственная обработка ScreenDrag)
var _drag_active: bool = false
var _drag_scroll: ScrollContainer = null
var _drag_start_win: Vector2 = Vector2.ZERO
var _drag_last_pos: Vector2 = Vector2.ZERO
var _drag_threshold_met: bool = false
var _drag_touch: int = -1

# --- виджеты режима исполнения
var lbl_exec_sub: Label
var exec_tutorial_box: VBoxContainer
var exec_alerts_box: VBoxContainer
var exec_plans_box: VBoxContainer
var exec_stats_label: Label
var exec_log_scroll: ScrollContainer
var exec_log_rt: RichTextLabel


func _ready() -> void:
	var force_mobile: bool = false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for a in args:
		if a == "--mobile":
			force_mobile = true
		elif a == "--uitest" or a.begins_with("--autoshot="):
			# отладочные прогоны не должны менять «Книгу службы» игрока
			ServiceBook.enabled = false
	ServiceBook.load_book()
	mobile = force_mobile or OS.has_feature("mobile")
	Ui.mobile = mobile
	Ui.setup()
	theme = Ui.theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# звук: настройки, синтез эффектов и щелчок для любой кнопки интерфейса
	Sfx.load_prefs()
	Sfx.setup(self)
	get_tree().node_added.connect(_on_node_added)
	if mobile:
		# портретная «телефонная» логическая ширина 480 (на планшете расширяется),
		# высота подстраивается под экран (expand)
		var win: Window = get_window()
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		win.content_scale_size = Vector2i(480, 880)
		if OS.has_feature("mobile"):
			DisplayServer.screen_set_keep_on(true)
	state = GameState.new()
	if GameData.DIFFICULTIES.has(ServiceBook.last_difficulty):
		state.difficulty = ServiceBook.last_difficulty
	_build_root()
	map_view.setup(state)
	resized.connect(_on_root_resized)
	_update_mobile_layout()
	# вступительный экран
	_show_intro()
	_do_refresh()
	# отладочный автопрогон для скриншотов: -- --autoshot=<папка>
	for a in args:
		if a.begins_with("--autoshot="):
			_run_autoshot(a.substr(11))
		elif a == "--uitest":
			_run_uitest()


# ====================================================================== ПОСТРОЕНИЕ КАРКАСА

func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.has_meta("sfx_hooked"):
		n.set_meta("sfx_hooked", true)
		(n as BaseButton).pressed.connect(_on_any_button_pressed)


func _on_any_button_pressed() -> void:
	Sfx.play("click", -9.0)


func _vbox(sep: int = 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _hbox(sep: int = 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


func _build_root() -> void:
	if mobile:
		_build_root_mobile()
		return
	var bg := ColorRect.new()
	bg.color = Ui.C_DESK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# ---------------- верхняя панель
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", Ui.sb(Ui.C_DARK, Ui.C_DARK_LINE, 0, 0, 14, 8))
	bar.custom_minimum_size = Vector2(0, 62)
	root.add_child(bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	bar.add_child(hb)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", -3)
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_child(Ui.label("ЗАСТАВА-85", 27, Ui.C_GOLD, "bold"))
	tv.add_child(Ui.label("12-я пограничная застава «Рассвет» · осень 1985", 12, Ui.C_CREAM_DIM))
	hb.add_child(tv)
	hb.add_child(Ui.spacer(true))
	var clock_box := HBoxContainer.new()
	clock_box.add_theme_constant_override("separation", 12)
	clock_box.alignment = BoxContainer.ALIGNMENT_CENTER
	lbl_clock = Ui.label("06:00", 32, Ui.C_CREAM, "mono")
	clock_box.add_child(lbl_clock)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 0)
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	lbl_phase = Ui.label("ПЛАНИРОВАНИЕ СУТОК", 13, Ui.C_GOLD, "bold")
	lbl_weather = Ui.label("Погода: Ясно", 12, Ui.C_CREAM_DIM)
	pv.add_child(lbl_phase)
	pv.add_child(lbl_weather)
	clock_box.add_child(pv)
	hb.add_child(clock_box)
	hb.add_child(Ui.spacer(true))
	speed_box = HBoxContainer.new()
	speed_box.add_theme_constant_override("separation", 3)
	speed_box.alignment = BoxContainer.ALIGNMENT_CENTER
	speed_box.add_child(Ui.label("ХОД ", 10, Ui.C_CREAM_DIM, "mono"))
	for v in [0, 1, 2, 4, 8, 16]:
		var txt: String = "ПАУЗА" if v == 0 else "×%d" % v
		var b := Ui.button(txt, "dark", 13, 32)
		b.custom_minimum_size = Vector2(54 if v == 0 else 40, 32)
		b.pressed.connect(_on_speed_pressed.bind(v))
		speed_box.add_child(b)
		speed_btns[v] = b
		_speed_styles[v] = ""
	hb.add_child(speed_box)
	var sep := ColorRect.new()
	sep.color = Ui.C_DARK_LINE
	sep.custom_minimum_size = Vector2(1, 34)
	sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(sep)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 0)
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.custom_minimum_size.x = 236
	var rl := Ui.label("ОЦЕНКА КОМЕНДАТУРЫ", 10, Ui.C_CREAM_DIM)
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rv.add_child(rl)
	lbl_rating = Ui.label("50 · УДОВЛЕТВОРИТЕЛЬНО", 15, Ui.C_GOLD, "bold")
	lbl_rating.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rv.add_child(lbl_rating)
	hb.add_child(rv)
	var btn_menu := Ui.button("МЕНЮ", "dark", 12, 32)
	btn_menu.pressed.connect(_on_menu_pressed)
	hb.add_child(btn_menu)
	var btn_help := Ui.button("СПРАВКА", "dark", 12, 32)
	btn_help.pressed.connect(_on_help_pressed)
	hb.add_child(btn_help)

	# ---------------- тело: карта + правая панель
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	root.add_child(body)

	var left_margin := MarginContainer.new()
	left_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_margin.add_theme_constant_override("margin_left", 10)
	left_margin.add_theme_constant_override("margin_right", 2)
	left_margin.add_theme_constant_override("margin_top", 6)
	left_margin.add_theme_constant_override("margin_bottom", 2)
	body.add_child(left_margin)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_margin.add_child(lv)
	map_holder = Control.new()
	map_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_holder.custom_minimum_size = Vector2(900, 540)
	lv.add_child(map_holder)
	map_view = MapView.new()
	map_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_holder.add_child(map_view)
	map_view.map_clicked.connect(_on_map_clicked)
	map_view.map_right_clicked.connect(_on_map_right_clicked)
	map_view.plan_clicked.connect(_on_plan_clicked)

	# всплывающее донесение о тревоге поверх карты
	alert_overlay = Ui.panel(Ui.C_RED_SOFT, Ui.C_RED, 2, 12)
	alert_overlay.anchor_left = 0.5
	alert_overlay.anchor_right = 0.5
	alert_overlay.anchor_top = 0.0
	alert_overlay.anchor_bottom = 0.0
	alert_overlay.offset_left = -330.0
	alert_overlay.offset_right = 330.0
	alert_overlay.offset_top = 10.0
	alert_overlay.offset_bottom = 10.0
	alert_overlay.grow_vertical = Control.GROW_DIRECTION_END
	alert_overlay.visible = false
	map_holder.add_child(alert_overlay)
	alert_overlay_box = VBoxContainer.new()
	alert_overlay_box.add_theme_constant_override("separation", 6)
	alert_overlay.add_child(alert_overlay_box)

	legend = LegendBar.new()
	lv.add_child(legend)

	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(412, 0)
	right_panel.add_theme_stylebox_override("panel", Ui.sb(Ui.C_PAPER, Ui.C_INK_SOFT, 1, 0, 12, 9))
	body.add_child(right_panel)
	right_root = VBoxContainer.new()
	right_root.add_theme_constant_override("separation", 6)
	right_panel.add_child(right_root)
	right_header = VBoxContainer.new()
	right_header.add_theme_constant_override("separation", 2)
	right_root.add_child(right_header)
	right_scroll = ScrollContainer.new()
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_root.add_child(right_scroll)
	right_content = VBoxContainer.new()
	right_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_content.add_theme_constant_override("separation", 8)
	right_scroll.add_child(right_content)
	right_footer = VBoxContainer.new()
	right_footer.add_theme_constant_override("separation", 6)
	right_root.add_child(right_footer)

	# ---------------- слой модальных окон (титул, справка, разбор, итоги)
	overlay_layer = Control.new()
	overlay_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_layer.visible = false
	add_child(overlay_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.07, 0.05, 0.80)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_layer.add_child(dim)
	overlay_center = CenterContainer.new()
	overlay_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_layer.add_child(overlay_center)


# ====================================================================== МОБИЛЬНЫЙ КАРКАС (ПОРТРЕТ)

func _build_root_mobile() -> void:
	var bg := ColorRect.new()
	bg.color = Ui.C_DESK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# контейнер безопасной зоны (вырезы камеры, скругления экрана)
	_safe_margin = MarginContainer.new()
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_safe_margin)
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 0)
	_safe_margin.add_child(root)

	# ---------------- верхняя панель (две строки)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", Ui.sb(Ui.C_DARK, Ui.C_DARK_LINE, 0, 0, 8, 5))
	root.add_child(bar)
	var bar_v := VBoxContainer.new()
	bar_v.add_theme_constant_override("separation", 4)
	bar.add_child(bar_v)
	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 7)
	bar_v.add_child(r1)
	var t1 := Ui.label("ЗАСТАВА-85", 19, Ui.C_GOLD, "bold")
	t1.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r1.add_child(t1)
	lbl_clock = Ui.label("06:00", 22, Ui.C_CREAM, "mono")
	lbl_clock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r1.add_child(lbl_clock)
	lbl_phase = Ui.label("ПЛАН · 1/12", 11, Ui.C_GOLD, "bold")
	lbl_phase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_phase.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lbl_phase.clip_text = true
	r1.add_child(lbl_phase)
	lbl_rating = Ui.label("50", 19, Ui.C_GOLD, "bold")
	lbl_rating.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lbl_rating.tooltip_text = "Оценка комендатуры"
	r1.add_child(lbl_rating)
	var btn_help := Ui.button("?", "dark", 15, 44)
	btn_help.custom_minimum_size = Vector2(44, 44)
	btn_help.tooltip_text = "Справка"
	btn_help.pressed.connect(_on_help_pressed)
	r1.add_child(btn_help)
	var btn_menu := Ui.button("≡", "dark", 20, 44)
	btn_menu.custom_minimum_size = Vector2(44, 44)
	btn_menu.tooltip_text = "Меню: сохранения, словарь, звук"
	btn_menu.pressed.connect(_on_menu_pressed)
	r1.add_child(btn_menu)
	lbl_weather = Ui.label("", 10, Ui.C_CREAM_DIM)
	lbl_weather.visible = false
	bar_v.add_child(lbl_weather)

	speed_box = HBoxContainer.new()
	speed_box.add_theme_constant_override("separation", 5)
	speed_box.alignment = BoxContainer.ALIGNMENT_CENTER
	for v in [0, 1, 2, 4, 8, 16]:
		var txt: String = "ПАУЗА" if v == 0 else "×%d" % v
		var b := Ui.button(txt, "dark", 13, 44)
		b.custom_minimum_size = Vector2(72 if v == 0 else 48, 44)
		b.pressed.connect(_on_speed_pressed.bind(v))
		speed_box.add_child(b)
		speed_btns[v] = b
		_speed_styles[v] = ""
	bar_v.add_child(speed_box)

	# ---------------- карта
	map_holder = Control.new()
	map_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_holder.custom_minimum_size = Vector2(0, 300)
	root.add_child(map_holder)
	map_view = MapView.new()
	map_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_holder.add_child(map_view)
	map_view.map_clicked.connect(_on_map_clicked)
	map_view.map_right_clicked.connect(_on_map_right_clicked)
	map_view.plan_clicked.connect(_on_plan_clicked)
	map_holder.resized.connect(_layout_alert_overlay)

	alert_overlay = Ui.panel(Ui.C_RED_SOFT, Ui.C_RED, 2, 10)
	# тревожная полоса располагается у нижнего края карты, чтобы не закрывать линию КСП
	alert_overlay.anchor_left = 0.5
	alert_overlay.anchor_right = 0.5
	alert_overlay.anchor_top = 1.0
	alert_overlay.anchor_bottom = 1.0
	alert_overlay.offset_left = -220.0
	alert_overlay.offset_right = 220.0
	alert_overlay.offset_top = -5.0
	alert_overlay.offset_bottom = -5.0
	alert_overlay.grow_vertical = Control.GROW_DIRECTION_BEGIN
	alert_overlay.visible = false
	alert_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	alert_overlay.gui_input.connect(_on_alert_overlay_input)
	map_holder.add_child(alert_overlay)
	alert_overlay_box = VBoxContainer.new()
	alert_overlay_box.add_theme_constant_override("separation", 3)
	alert_overlay.add_child(alert_overlay_box)

	# ---------------- компактная легенда
	var lm := MarginContainer.new()
	lm.add_theme_constant_override("margin_left", 8)
	lm.add_theme_constant_override("margin_right", 8)
	lm.add_theme_constant_override("margin_top", 2)
	lm.add_theme_constant_override("margin_bottom", 0)
	root.add_child(lm)
	legend = LegendBar.new()
	legend.compact = true
	legend.custom_minimum_size = Vector2(0, 22)
	lm.add_child(legend)

	# ---------------- нижняя панель (план / редактор / обстановка)
	var right_panel := PanelContainer.new()
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", Ui.sb(Ui.C_PAPER, Ui.C_INK_SOFT, 1, 0, 11, 7))
	root.add_child(right_panel)
	right_root = VBoxContainer.new()
	right_root.add_theme_constant_override("separation", 5)
	right_panel.add_child(right_root)
	right_header = VBoxContainer.new()
	right_header.add_theme_constant_override("separation", 1)
	right_root.add_child(right_header)
	right_scroll = ScrollContainer.new()
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_scroll.scroll_deadzone = 8
	right_root.add_child(right_scroll)
	right_content = VBoxContainer.new()
	right_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_content.add_theme_constant_override("separation", 7)
	right_scroll.add_child(right_content)
	right_footer = VBoxContainer.new()
	right_footer.add_theme_constant_override("separation", 5)
	right_root.add_child(right_footer)

	# ---------------- слой модальных окон
	overlay_layer = Control.new()
	overlay_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_layer.visible = false
	add_child(overlay_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.07, 0.05, 0.84)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_layer.add_child(dim)
	overlay_center = CenterContainer.new()
	overlay_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_layer.add_child(overlay_center)


func _apply_safe_area() -> void:
	if _safe_margin == null or not OS.has_feature("mobile"):
		return
	var ws: Vector2i = DisplayServer.window_get_size()
	if ws.x <= 0 or ws.y <= 0:
		return
	var sa: Rect2i = DisplayServer.get_display_safe_area()
	var k: float = size.x / float(ws.x)
	var top: int = clampi(int(ceil(float(sa.position.y) * k)), 0, 64)
	var left: int = clampi(int(ceil(float(sa.position.x) * k)), 0, 32)
	var right: int = clampi(int(ceil(float(ws.x - sa.end.x) * k)), 0, 32)
	var bottom: int = 0
	# нижний отступ — только если система сообщает о безопасной зоне снизу
	if sa.end.y > 0 and sa.end.y < ws.y:
		bottom = clampi(int(ceil(float(ws.y - sa.end.y) * k)), 0, 48)
	_safe_margin.add_theme_constant_override("margin_top", top)
	_safe_margin.add_theme_constant_override("margin_bottom", bottom)
	_safe_margin.add_theme_constant_override("margin_left", left)
	_safe_margin.add_theme_constant_override("margin_right", right)


func _update_mobile_layout() -> void:
	if not mobile or map_holder == null:
		return
	_apply_safe_area()
	# высота карты = ширина * 20/32 + поля, чтобы карта занимала всю ширину экрана
	var w: float = maxf(320.0, size.x - 16.0)
	var tp: float = (w - 28.0) / float(MapData.COLS)
	var h_by_w: float = ceil(tp * float(MapData.ROWS) + 24.0)
	# ...но не больше ~46% высоты экрана: на планшетах в альбомной ориентации панель тоже должна помещаться
	var h_cap: float = maxf(220.0, floor(size.y * 0.46))
	map_holder.custom_minimum_size.y = minf(h_by_w, h_cap)
	_layout_alert_overlay()


func _on_root_resized() -> void:
	if mobile:
		_update_mobile_layout()


func _layout_alert_overlay() -> void:
	if alert_overlay == null or map_holder == null:
		return
	if mobile:
		var ow: float = maxf(280.0, map_holder.size.x - 12.0)
		alert_overlay.offset_left = -ow * 0.5
		alert_overlay.offset_right = ow * 0.5
		alert_overlay.offset_top = -5.0
		alert_overlay.offset_bottom = -5.0
	else:
		alert_overlay.offset_left = -330.0
		alert_overlay.offset_right = 330.0
		alert_overlay.offset_top = 10.0
		alert_overlay.offset_bottom = 10.0


func _modal_w(desired: float) -> float:
	if mobile:
		return maxf(280.0, minf(desired, size.x - 16.0))
	return desired


func _modal_pad() -> int:
	return 16 if mobile else 24


# ====================================================================== МОДАЛЬНЫЕ ОКНА

# ---- события с выбором (волна 5) ----

func _sync_event_modal() -> void:
	if not GameData.WAVE5_ENABLED:
		return
	if overlay_kind != "":
		return
	if state.mode == "planning" and not state.pending_event.is_empty():
		_show_event_modal(state.pending_event)
	elif state.mode == "execution" and state.choice_pending and not state.pending_choice.is_empty() and state.unhandled_alerts().is_empty():
		_show_event_modal(state.pending_choice)


func _show_event_modal(ev: Dictionary) -> void:
	var is_mid: bool = str(ev.get("phase", "morning")) == "midday"
	var p := Ui.panel(Ui.C_PAPER, Ui.C_RED_DARK if is_mid else Ui.C_GREEN, 2, _modal_pad())
	p.custom_minimum_size = Vector2(_modal_w(720), 0)
	var v := _vbox(7)
	p.add_child(v)
	var kick: String = ("СРОЧНОЕ ДОНЕСЕНИЕ · " + state.clock_str()) if is_mid else "УТРЕННЕЕ ДОНЕСЕНИЕ · 06:00"
	v.add_child(Ui.label(kick, 11.5, Ui.C_RED_DARK if is_mid else Ui.C_INK_SOFT, "mono"))
	var title := Ui.label(str(ev.get("title", "СОБЫТИЕ")), 19 if mobile else 24, Ui.C_GREEN, "bold", true)
	v.add_child(title)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, clampf(size.y - 420.0, 180.0, 420.0) if mobile else 360.0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 8
	v.add_child(sc)
	var c := _vbox(8)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(c)
	var txt := Ui.label(str(ev.get("text", "")), 14 if mobile else 15, Ui.C_INK, "body", true)
	txt.add_theme_constant_override("line_spacing", 2)
	c.add_child(txt)
	var opts: Array = ev.get("options", [])
	for i in range(opts.size()):
		var opt: Dictionary = opts[i]
		var card := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_FAINT, 1, 8)
		var cv := _vbox(3)
		card.add_child(cv)
		var b := Ui.button(str(opt.get("label", "Выбрать")), "primary" if i == 0 else "green_soft", 14 if mobile else 15, 46)
		b.pressed.connect(_on_event_option.bind(ev, opt))
		cv.add_child(b)
		var hint: String = str(opt.get("hint", ""))
		if hint != "":
			var hl := Ui.label(hint, 11.5 if mobile else 12, Ui.C_INK_SOFT, "italic", true)
			cv.add_child(hl)
		c.add_child(card)
	v.add_child(Ui.label("Решение обязательно. Esc и кнопка «Назад» донесение не закрывают.", 10.5 if mobile else 11, Ui.C_INK_SOFT, "italic", true))
	_set_modal(p, "event")
	if is_mid:
		Sfx.play("alert", -10.0)
	else:
		Sfx.play("click", -4.0)


func _on_event_option(ev: Dictionary, opt: Dictionary) -> void:
	if overlay_kind != "event":
		return
	var is_mid: bool = str(ev.get("phase", "morning")) == "midday"
	var positive: bool = false
	for op in opt.get("ops", []):
		if op is Dictionary and (int(op.get("value", 0)) > 0 or float(op.get("delta", 0.0)) > 0.0 or float(op.get("morale", 0.0)) > 0.0 or float(op.get("all", 0.0)) > 0.0):
			positive = true
	state.resolve_event_choice(ev, opt)
	_hide_modal()
	Sfx.play("good" if positive else "click", -6.0)
	if is_mid and state.mode == "execution":
		state.speed = last_speed if last_speed > 0 else 4
		_alert_sig_reset()
	state.save_game("auto")
	_do_refresh()


func _set_modal(panel: Control, kind: String) -> void:
	Ui.clear(overlay_center)
	overlay_panel = panel
	overlay_center.add_child(panel)
	overlay_layer.visible = true
	overlay_kind = kind


func _hide_modal() -> void:
	Ui.clear(overlay_center)
	overlay_panel = null
	overlay_layer.visible = false
	overlay_kind = ""
	_alert_ov_sig = ""


func _show_intro() -> void:
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, 16 if mobile else 30)
	p.custom_minimum_size = Vector2(_modal_w(840), 0)
	var v := _vbox(7 if mobile else 10)
	p.add_child(v)
	var title := Ui.label("ЗАСТАВА-85", 42 if mobile else 54, Ui.C_GREEN, "bold")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Ui.label("12-я пограничная застава «Рассвет» · осень 1985 года", 13 if mobile else 17, Ui.C_INK_SOFT, "italic", mobile)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(Ui.gap(2))
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	v.add_child(Ui.gap(2))
	var body := Ui.label(GameData.INTRO_TEXT, 15 if mobile else 16, Ui.C_INK, "body", true)
	body.add_theme_constant_override("line_spacing", 3 if mobile else 4)
	v.add_child(body)
	v.add_child(Ui.gap(2))
	v.add_child(Ui.hline(Ui.C_INK_FAINT))
	# выбор сложности кампании
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 5)
	drow.alignment = BoxContainer.ALIGNMENT_CENTER
	var dlbl := Ui.label("СЛОЖНОСТЬ:", 10.5, Ui.C_INK_SOFT, "mono")
	dlbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	drow.add_child(dlbl)
	for dkey in GameData.DIFFICULTY_ORDER:
		var dinfo: Dictionary = GameData.DIFFICULTIES[dkey]
		var dbtn := Ui.button(str(dinfo.name), "primary" if str(dkey) == state.difficulty else "ghost", 12 if mobile else 13, 36)
		dbtn.pressed.connect(_on_difficulty_chosen.bind(str(dkey)))
		drow.add_child(dbtn)
	v.add_child(drow)
	var ddesc := Ui.label(str(GameData.DIFFICULTIES.get(state.difficulty, {}).get("desc", "")), 11.5 if mobile else 12.5, Ui.C_INK_SOFT, "italic", true)
	ddesc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(ddesc)
	var ctrl_txt: String = "Касание — выбрать наряд или указать точку. Справка — кнопка «?» вверху." if mobile else "ПРОБЕЛ — пауза/продолжить · 1–5 — скорость ×1/×2/×4/×8/×16 · ЛКМ — выбрать наряд или указать точку · ПКМ — отмена"
	var ctrl := Ui.label(ctrl_txt, 11 if mobile else 12, Ui.C_INK_SOFT, "mono")
	ctrl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(ctrl)
	if ServiceBook.campaigns > 0:
		var career_txt: String = "Лучший результат: %d (%s) · медалей: %d из %d" % [int(round(ServiceBook.best_rating)), ServiceBook.word_for_rating(ServiceBook.best_rating), ServiceBook.medal_count(), GameData.MEDAL_ORDER.size()]
		var cl := Ui.label(career_txt, 11.5 if mobile else 13, Ui.C_GOLD_DARK, "bold")
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(cl)
	var auto_info: Dictionary = state.slot_info("auto")
	if not auto_info.is_empty():
		var bcont := Ui.button("ПРОДОЛЖИТЬ: ДЕНЬ %d · %s" % [int(auto_info.day), str(auto_info.date)], "green_soft", 15 if mobile else 17, 44)
		bcont.pressed.connect(_on_continue_pressed)
		v.add_child(bcont)
	var btn := Ui.button("ПРИНЯТЬ ДЕЛА ЗАСТАВЫ", "primary", 18 if mobile else 20, 48)
	btn.pressed.connect(_on_intro_start)
	v.add_child(btn)
	_set_modal(p, "intro")


func _on_difficulty_chosen(d: String) -> void:
	if not GameData.DIFFICULTIES.has(d):
		return
	state.difficulty = d
	if overlay_kind == "intro":
		_show_intro()
	else:
		request_refresh()


func _on_intro_start() -> void:
	_hide_modal()
	state.start_campaign()
	ServiceBook.last_difficulty = state.difficulty
	ServiceBook.save_book()
	state.save_game("auto")
	current_view = "planning"
	selected_plan_id = -1
	_reset_scroll = true
	_alert_sig_reset()
	map_view.refresh()
	_do_refresh()


func _on_continue_pressed() -> void:
	if not state.load_game("auto"):
		_show_intro()
		_do_refresh()
		return
	_hide_modal()
	_after_load()


func _alert_sig_reset() -> void:
	_alert_ov_sig = ""
	_exec_sig_last = ""
	_exec_log_count = -1
	_alert_sound_id = -1
	_last_autosave_t = state.day_time


## Приводит интерфейс в соответствие с загруженным состоянием (из любого сохранения).
func _after_load() -> void:
	selected_plan_id = -1
	_move_armed = false
	editing_clear()
	_alert_sig_reset()
	_reset_scroll = true
	exec_alerts_box = null
	exec_plans_box = null
	if state.mode == "debrief":
		current_view = "execution"
		_setup_execution_ui()
		_do_refresh()
		_show_debrief()
	elif state.mode == "execution":
		current_view = "execution"
		_setup_execution_ui()
		_do_refresh()
	else:
		state.mode = "planning"
		current_view = "planning"
		map_view.selected_plan_id = -1
		map_view.editor = {}
		map_view.refresh()
		_do_refresh()


func _on_help_pressed() -> void:
	if overlay_kind == "help":
		_on_help_close()
		return
	if overlay_kind not in ["", "menu", "glossary"]:
		return
	_show_help()


func _pause_for_overlay() -> void:
	if state.mode == "execution" and state.speed > 0:
		last_speed = state.speed
		state.speed = 0
		if overlay_kind == "":
			state.save_game("auto")


func _show_help() -> void:
	_pause_for_overlay()
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, _modal_pad())
	p.custom_minimum_size = Vector2(_modal_w(900), 0)
	var v := _vbox(8)
	p.add_child(v)
	var h := _hbox(8)
	h.add_child(Ui.label("СПРАВКА", 20 if mobile else 24, Ui.C_GREEN, "bold"))
	h.add_child(Ui.spacer(true))
	var bgloss := Ui.button("СЛОВАРЬ", "green_soft", 13, 30)
	bgloss.pressed.connect(_show_glossary)
	h.add_child(bgloss)
	var bclose := Ui.button("ПОНЯТНО", "primary", 13, 30)
	bclose.pressed.connect(_on_help_close)
	h.add_child(bclose)
	v.add_child(h)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, clampf(size.y - 250.0, 260.0, 860.0) if mobile else 640.0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 8
	v.add_child(sc)
	var txt := Ui.label(GameData.help_text(), 15 if mobile else 14, Ui.C_INK, "body", true)
	txt.add_theme_constant_override("line_spacing", 3)
	sc.add_child(txt)
	_set_modal(p, "help")


func _show_glossary() -> void:
	_pause_for_overlay()
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, _modal_pad())
	p.custom_minimum_size = Vector2(_modal_w(860), 0)
	var v := _vbox(8)
	p.add_child(v)
	var h := _hbox(8)
	h.add_child(Ui.label("СЛОВАРЬ ТЕРМИНОВ", 19 if mobile else 24, Ui.C_GREEN, "bold"))
	h.add_child(Ui.spacer(true))
	var bback := Ui.button("К СПРАВКЕ", "green_soft", 12, 30)
	bback.pressed.connect(_show_help)
	h.add_child(bback)
	var bclose := Ui.button("ПОНЯТНО", "primary", 13, 30)
	bclose.pressed.connect(_on_help_close)
	h.add_child(bclose)
	v.add_child(h)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, clampf(size.y - 250.0, 260.0, 860.0) if mobile else 640.0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 8
	v.add_child(sc)
	var c := _vbox(8)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(c)
	for item in GameData.glossary():
		var card := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_FAINT, 1, 8)
		var cv := _vbox(2)
		card.add_child(cv)
		cv.add_child(Ui.label(str(item[0]), 13.5 if mobile else 14.5, Ui.C_GREEN, "bold", true))
		var dl := Ui.label(str(item[1]), 12.5 if mobile else 13, Ui.C_INK, "body", true)
		dl.add_theme_constant_override("line_spacing", 2)
		cv.add_child(dl)
		c.add_child(card)
	_set_modal(p, "glossary")


func _on_help_close() -> void:
	_hide_modal()
	_do_refresh()


# ====================================================================== МЕНЮ, СОХРАНЕНИЯ, ЗВУК

func _on_menu_pressed() -> void:
	if overlay_kind in ["menu", "book"]:
		_on_help_close()
		return
	if overlay_kind not in ["", "help", "glossary"]:
		return
	_pause_for_overlay()
	_menu_note = ""
	_show_menu()


## «Книга службы»: карьера, лучший результат и медали между кампаниями.
func _show_service_book() -> void:
	_pause_for_overlay()
	ServiceBook.load_book()
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, _modal_pad())
	p.custom_minimum_size = Vector2(_modal_w(860), 0)
	var v := _vbox(8)
	p.add_child(v)
	var h := _hbox(8)
	h.add_child(Ui.label("КНИГА СЛУЖБЫ", 19 if mobile else 24, Ui.C_GREEN, "bold"))
	h.add_child(Ui.spacer(true))
	var bback := Ui.button("К МЕНЮ", "green_soft", 12, 30)
	bback.pressed.connect(_show_menu)
	h.add_child(bback)
	var bclose := Ui.button("ПОНЯТНО", "primary", 13, 30)
	bclose.pressed.connect(_on_help_close)
	h.add_child(bclose)
	v.add_child(h)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, clampf(size.y - 250.0, 260.0, 820.0) if mobile else 600.0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 8
	v.add_child(sc)
	var c := _vbox(8)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(c)
	# карьера
	var best_txt: String = "пока нет завершённых кампаний"
	if ServiceBook.campaigns > 0:
		best_txt = "лучший результат: %d (%s)" % [int(round(ServiceBook.best_rating)), ServiceBook.word_for_rating(ServiceBook.best_rating)]
	var top := Ui.panel(Ui.C_WARN_SOFT, Ui.C_GOLD_DARK, 1, 9)
	var tv := _vbox(3)
	top.add_child(tv)
	tv.add_child(Ui.label("КАРЬЕРА", 11, Ui.C_GOLD_DARK, "mono"))
	tv.add_child(Ui.label("Кампаний завершено: %d · %s · медалей: %d из %d" % [ServiceBook.campaigns, best_txt, ServiceBook.medal_count(), GameData.MEDAL_ORDER.size()], 12.5 if mobile else 13.5, Ui.C_INK, "bold", true))
	if ServiceBook.campaigns > 0:
		tv.add_child(Ui.label("Задержано всего: %d · упущено: %d · контрабанды изъято: %d руб. · вооружённых групп: %d · автомобилей: %d" % [ServiceBook.total_detained, ServiceBook.total_escaped, ServiceBook.total_contraband, ServiceBook.total_armed, ServiceBook.total_cars], 12, Ui.C_INK_SOFT, "body", true))
	c.add_child(top)
	# медали
	for id in GameData.MEDAL_ORDER:
		var info: Dictionary = ServiceBook.medal_info(str(id))
		if info.is_empty():
			continue
		var got: bool = ServiceBook.has_medal(str(id))
		var card := Ui.panel(Ui.C_PAPER_LIGHT if got else Ui.C_PAPER_DARK, Ui.C_GOLD_DARK if got else Ui.C_INK_FAINT, 1, 7)
		var ch := _hbox(8)
		card.add_child(ch)
		var star := Ui.label("★" if got else "☆", 18, Ui.C_GOLD_DARK if got else Ui.C_INK_FAINT, "bold")
		star.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ch.add_child(star)
		var cv := _vbox(1)
		cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ch.add_child(cv)
		cv.add_child(Ui.label(str(info.name) + ("" if got else " — не получена"), 12.5 if mobile else 13.5, Ui.C_INK if got else Ui.C_INK_SOFT, "bold", true))
		cv.add_child(Ui.label(str(info.desc), 11.5 if mobile else 12.5, Ui.C_INK if got else Ui.C_INK_SOFT, "body", true))
		c.add_child(card)
	# хроника последней смены: принятые решения
	if not ServiceBook.last_chronicle.is_empty():
		c.add_child(Ui.label("ХРОНИКА ПОСЛЕДНЕЙ СМЕНЫ", 11.5, Ui.C_INK_SOFT, "bold"))
		for line in ServiceBook.last_chronicle:
			c.add_child(Ui.label("• " + str(line), 12 if mobile else 12.5, Ui.C_INK_SOFT, "body", true))
	_set_modal(p, "book")


func _slot_title(slot: String) -> String:
	match slot:
		"auto":
			return "Автосохранение"
		"slot1":
			return "Сохранение 1"
		"slot2":
			return "Сохранение 2"
	return "Сохранение 3"


func _show_menu() -> void:
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, _modal_pad())
	p.custom_minimum_size = Vector2(_modal_w(760), 0)
	var v := _vbox(8)
	p.add_child(v)
	var h := _hbox(8)
	h.add_child(Ui.label("МЕНЮ", 20 if mobile else 24, Ui.C_GREEN, "bold"))
	h.add_child(Ui.spacer(true))
	var bclose := Ui.button("ПРОДОЛЖИТЬ", "primary", 13, 32)
	bclose.pressed.connect(_on_help_close)
	h.add_child(bclose)
	v.add_child(h)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	v.add_child(row)
	var bh := Ui.button("СПРАВКА", "green_soft", 13, 38)
	bh.pressed.connect(_show_help)
	row.add_child(bh)
	var bg := Ui.button("СЛОВАРЬ ТЕРМИНОВ", "green_soft", 13, 38)
	bg.pressed.connect(_show_glossary)
	row.add_child(bg)
	var bb := Ui.button("КНИГА СЛУЖБЫ", "green_soft", 13, 38)
	bb.pressed.connect(_show_service_book)
	row.add_child(bb)
	var bs := Ui.button("ЗВУК: ВКЛ" if Sfx.enabled else "ЗВУК: ВЫКЛ", "green_soft" if Sfx.enabled else "ghost", 13, 38)
	bs.pressed.connect(_toggle_sound)
	row.add_child(bs)
	if _menu_note != "":
		v.add_child(Ui.label(_menu_note, 12, C_GREEN_DARKEN, "bold", true))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, clampf(size.y - 300.0, 200.0, 560.0) if mobile else 430.0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 8
	v.add_child(sc)
	var c := _vbox(7)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(c)
	c.add_child(Ui.label("СОХРАНЕНИЯ (один формат для ПК и телефона)", 11.5, Ui.C_INK_SOFT, "bold"))
	c.add_child(Ui.label("Игра сохраняется сама: в начале суток, в ходе дня, при паузе и после разбора. Своё сохранение можно записать в один из трёх слотов.", 11.5, Ui.C_INK_SOFT, "italic", true))
	for slot in GameState.SAVE_SLOTS:
		c.add_child(_save_slot_row(str(slot)))
	_set_modal(p, "menu")


func _save_slot_row(slot: String) -> Control:
	var info: Dictionary = state.slot_info(slot)
	var card := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_FAINT, 1, 7)
	var v := _vbox(4)
	card.add_child(v)
	var top := _hbox(6)
	top.add_child(Ui.label(_slot_title(slot), 12.5, Ui.C_INK, "bold"))
	var sub_txt: String = "пусто"
	if not info.is_empty():
		sub_txt = "день %d · %s · оценка %d · %s · %s" % [int(info.day), str(info.date), int(round(float(info.rating))), str(info.mode_text), str(info.saved_at)]
	var sl := Ui.label(sub_txt, 10.5, Ui.C_INK_SOFT, "mono", true)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(sl)
	v.add_child(top)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 4)
	var can_save: bool = state.mode in ["planning", "execution", "debrief"]
	if can_save:
		var bsave := Ui.button("СОХРАНИТЬ", "green_soft", 12, 32)
		bsave.pressed.connect(_on_save_slot.bind(slot))
		flow.add_child(bsave)
	if not info.is_empty():
		var bload := Ui.button("ЗАГРУЗИТЬ", "primary", 12, 32)
		bload.pressed.connect(_on_load_slot.bind(slot))
		flow.add_child(bload)
		var bdel := Ui.button("УДАЛИТЬ", "ghost", 12, 32)
		bdel.pressed.connect(_on_delete_slot.bind(slot))
		flow.add_child(bdel)
	v.add_child(flow)
	return card


func _on_save_slot(slot: String) -> void:
	if state.save_game(slot):
		_menu_note = "Сохранено: %s (день %d)." % [_slot_title(slot), state.day]
		Sfx.play("good", -6.0)
	else:
		_menu_note = "Не удалось сохранить: сейчас игру записать нельзя."
	_show_menu()


func _on_load_slot(slot: String) -> void:
	if state.load_game(slot):
		_hide_modal()
		_after_load()
	else:
		_menu_note = "Не удалось загрузить сохранение."
		_show_menu()


func _on_delete_slot(slot: String) -> void:
	state.delete_save(slot)
	_menu_note = "Сохранение удалено: %s." % _slot_title(slot)
	_show_menu()


func _toggle_sound() -> void:
	Sfx.enabled = not Sfx.enabled
	Sfx.save_prefs()
	if overlay_kind == "menu":
		_show_menu()
	else:
		request_refresh()


func _show_debrief() -> void:
	var s: Dictionary = state.day_summary
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, _modal_pad())
	p.custom_minimum_size = Vector2(_modal_w(820), 0)
	var v := _vbox(7 if mobile else 8)
	p.add_child(v)
	var title := Ui.label("РАЗБОР СУТОК", 20 if mobile else 26, Ui.C_GREEN, "bold")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Ui.label("День %d из %d · %s · погода: %s" % [int(s.day), GameData.DAYS, str(s.date), str(s.weather)], 12 if mobile else 13, Ui.C_INK_SOFT, "italic", mobile)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))

	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, clampf(size.y - 330.0, 240.0, 470.0) if mobile else 470.0)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 8
	v.add_child(sc)
	var c := _vbox(8)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(c)

	# результаты по нарушителям
	var results: Array = s.get("results", [])
	c.add_child(Ui.label("ОБСТАНОВЛЕНИЕ НА УЧАСТКЕ", 12, Ui.C_INK_SOFT, "bold"))
	for r in results:
		var detained: bool = r.outcome == "detained"
		var is_decoy: bool = r.type == "decoy"
		var bg: Color = Ui.C_GREEN_SOFT if detained else (Ui.C_PAPER_DARK if (is_decoy and not detained) else Ui.C_RED_SOFT)
		var bcol: Color = Ui.C_GREEN_L if detained else (Ui.C_INK_FAINT if (is_decoy and not detained) else Ui.C_RED)
		var card := Ui.panel(bg, bcol, 1, 8)
		var ch := _hbox(10)
		card.add_child(ch)
		var badge_txt: String = "ЗАДЕРЖАН" if detained else ("СКРЫЛСЯ" if is_decoy else "УШЁЛ")
		if is_decoy and detained:
			badge_txt = "ЗАДЕРЖАНА"
		var badge := Ui.label(badge_txt, 11, Ui.C_CREAM if not (is_decoy and not detained) else Ui.C_INK, "mono")
		var bpanel := Ui.panel(Ui.C_GREEN if detained else (Ui.C_INK_FAINT if is_decoy else Ui.C_RED), Ui.C_INK, 0, 6)
		bpanel.custom_minimum_size = Vector2(104, 0)
		bpanel.add_child(badge)
		bpanel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ch.add_child(bpanel)
		var mid := _vbox(1)
		mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nm := Ui.label("%s · сектор №%d" % [str(r.name), int(r.sector)], 14, Ui.C_INK, "bold")
		mid.add_child(nm)
		var dtxt: String = str(r.text)
		if dtxt == "":
			dtxt = "Нарушитель не был замечен на участке." if not detained else ""
		var dl := Ui.label(dtxt, 12.5, Ui.C_INK_SOFT, "body", true)
		mid.add_child(dl)
		ch.add_child(mid)
		var pts: int = int(r.points)
		var pl := Ui.label("%+d" % pts if pts != 0 else "0", 18, Ui.C_GREEN if pts > 0 else (Ui.C_RED_DARK if pts < 0 else Ui.C_INK_SOFT), "bold")
		pl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pl.custom_minimum_size.x = 44
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ch.add_child(pl)
		c.add_child(card)

	# приказ дня
	var od := Ui.label("Приказ дня (сектор №%d): %s" % [int(s.priority_sector), "выполнен, +5 к оценке" if bool(s.order_done) else "не выполнен — нарушитель прошёл в секторе"] , 13.5, Ui.C_GREEN if bool(s.order_done) else Ui.C_RED_DARK, "bold")
	od.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	c.add_child(od)

	# задача дня
	var tsk: Dictionary = s.get("task", {})
	if not tsk.is_empty():
		var tdone: bool = int(tsk.get("done", 0)) == 1
		var ttxt: String = "Задача дня: %s — %s" % [str(tsk.get("text", "")), ("выполнена, +%d к оценке" % int(tsk.get("bonus", 0))) if tdone else "не выполнена (штрафа нет)"]
		var tl := Ui.label(ttxt, 13.5, C_GREEN_DARKEN if tdone else Ui.C_INK_SOFT, "bold", true)
		c.add_child(tl)

	# начисления и списания
	c.add_child(Ui.hline(Ui.C_INK_FAINT))
	c.add_child(Ui.label("НАЧИСЛЕНИЯ И СПИСАНИЯ", 12, Ui.C_INK_SOFT, "bold"))
	var events: Array = s.get("events", [])
	if events.is_empty():
		c.add_child(Ui.label("Изменений оценки нет.", 13, Ui.C_INK_SOFT, "italic"))
	for e in events:
		var eh := _hbox(8)
		var et := Ui.label(str(e.text), 13, Ui.C_INK, "body", true)
		et.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eh.add_child(et)
		var ep: int = int(e.points)
		eh.add_child(Ui.label("%+d" % ep, 14, Ui.C_GREEN if ep > 0 else Ui.C_RED_DARK, "bold"))
		c.add_child(eh)

	# статистика дня
	c.add_child(Ui.hline(Ui.C_INK_FAINT))
	var ds: Dictionary = s.get("stats", {})
	var st_txt: String = "Задержано: %d · упущено: %d · раненых: %d · погибших: %d · ложных выездов: %d" % [int(ds.get("detained", 0)), int(ds.get("escaped", 0)), int(ds.get("wounded", 0)), int(ds.get("killed", 0)), int(ds.get("false_searches", 0))]
	var stl := Ui.label(st_txt, 12.5, Ui.C_INK_SOFT, "body", true)
	c.add_child(stl)
	if int(ds.get("contraband_rub", 0)) > 0 or float(ds.get("drugs_kg", 0.0)) > 0.0 or float(ds.get("fish_kg", 0.0)) > 0.0:
		var iz: Array = []
		if int(ds.get("contraband_rub", 0)) > 0:
			iz.append("контрабанды на %d руб." % int(ds.contraband_rub))
		if float(ds.get("drugs_kg", 0.0)) > 0.0:
			iz.append("наркотиков %.1f кг" % float(ds.drugs_kg))
		if float(ds.get("fish_kg", 0.0)) > 0.0:
			iz.append("рыбы %.0f кг" % float(ds.fish_kg))
		c.add_child(Ui.label("Изъято: " + ", ".join(iz) + ".", 12.5, Ui.C_INK_SOFT, "body", true))
	# работы и состояние заставы
	var wdone: Array = s.get("works", [])
	var olog: Array = s.get("outpost", [])
	var dec: String = str(s.get("decision", ""))
	if not wdone.is_empty() or not olog.is_empty() or dec != "":
		c.add_child(Ui.hline(Ui.C_INK_FAINT))
		c.add_child(Ui.label("РАБОТЫ И СОСТОЯНИЕ ЗАСТАВЫ", 12, Ui.C_INK_SOFT, "bold"))
		if dec != "":
			c.add_child(Ui.label("Решение дня: " + dec, 12.5, Ui.C_GOLD_DARK, "bold", true))
		for w in wdone:
			var wh := _hbox(6)
			wh.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var ws := Ui.label("✔", 12, C_GREEN_DARKEN, "bold")
			ws.mouse_filter = Control.MOUSE_FILTER_IGNORE
			wh.add_child(ws)
			var wt := Ui.label(str(w.get("text", "")), 12.5, Ui.C_INK, "body", true)
			wt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			wh.add_child(wt)
			c.add_child(wh)
		for line in olog:
			c.add_child(Ui.label("• " + str(line), 12.5, Ui.C_INK_SOFT, "body", true))

	# хроника решений (события с выбором) — последние записи
	var chron: Array = state.chronicle
	if not chron.is_empty():
		c.add_child(Ui.hline(Ui.C_INK_FAINT))
		c.add_child(Ui.label("ХРОНИКА СОБЫТИЙ", 12, Ui.C_INK_SOFT, "bold"))
		var from_i: int = maxi(0, chron.size() - 8)
		for ci in range(from_i, chron.size()):
			c.add_child(Ui.label("• " + str(chron[ci]), 12.5, Ui.C_INK_SOFT, "body", true))

	# повышения квалификации бойцов — каждый отдельной строкой, чтобы легко читалось
	var lv_up: Array = s.get("levelups", [])
	if not lv_up.is_empty():
		c.add_child(Ui.hline(Ui.C_INK_FAINT))
		c.add_child(Ui.label("ПОВЫШЕНИЕ КВАЛИФИКАЦИИ", 12, Ui.C_INK_SOFT, "bold"))
		for e in lv_up:
			var lrow := _hbox(6)
			lrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var lstar := Ui.label("★", 12.5, Ui.C_GOLD_DARK, "bold")
			lstar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			lstar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lrow.add_child(lstar)
			var ltxt := Ui.label(str(e.get("text", "")), 13, C_GREEN_DARKEN, "body", true)
			ltxt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ltxt.mouse_filter = Control.MOUSE_FILTER_IGNORE
			lrow.add_child(ltxt)
			c.add_child(lrow)

	# итог по оценке
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	var total_row := _hbox(10)
	var a: float = float(s.start_rating)
	var b: float = float(s.end_rating)
	var left_txt: String = ("Оценка: %d → %d" if mobile else "Оценка комендатуры: %d → %d") % [int(round(a)), int(round(b))]
	var tl := Ui.label(left_txt, 15 if mobile else 19, Ui.C_INK, "bold")
	total_row.add_child(tl)
	total_row.add_child(Ui.spacer(true))
	var dlta: int = int(round(b - a))
	var dcol: Color = Ui.C_GREEN if dlta > 0 else (Ui.C_RED_DARK if dlta < 0 else Ui.C_INK_SOFT)
	total_row.add_child(Ui.label("%+d · %s" % [dlta, Ui.rating_word(b)], 13 if mobile else 17, dcol, "bold"))
	v.add_child(total_row)

	if state.pending_reward:
		var rn := Ui.label("Командование выделило заставе улучшение: после разбора вы сможете его выбрать.", 12.5, Ui.C_GOLD_DARK, "bold", true)
		rn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(rn)
	var btn := Ui.button("К ПЛАНИРОВАНИЮ СЛЕДУЮЩИХ СУТОК" if state.day < GameData.DAYS else "ИТОГОВАЯ ОЦЕНКА СЛУЖБЫ", "primary" if state.day < GameData.DAYS else "gold", 16 if mobile else 18, 48)
	btn.pressed.connect(_on_debrief_continue)
	v.add_child(btn)
	# нельзя закрыть разбор случайным Esc
	_set_modal(p, "debrief")


func _on_debrief_continue() -> void:
	if overlay_kind != "debrief":
		return
	_hide_modal()
	selected_plan_id = -1
	var dl: float = float(state.day_summary.get("end_rating", state.rating)) - float(state.day_summary.get("start_rating", state.rating))
	Sfx.play("good" if dl >= 0.0 else "bad", -7.0)
	if state.pending_reward:
		_show_reward()
		return
	_continue_after_debrief()


func _continue_after_debrief() -> void:
	state.end_day_continue()
	if state.mode == "end":
		_show_end()
		_do_refresh()
		return
	if state.tutorial_step >= 4:
		state.tutorial_step = -1
	current_view = "planning"
	_reset_scroll = true
	state.save_game("auto")
	_alert_sig_reset()
	map_view.refresh()
	_do_refresh()


func _show_reward() -> void:
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, _modal_pad())
	p.custom_minimum_size = Vector2(_modal_w(720), 0)
	var v := _vbox(8)
	p.add_child(v)
	var title := Ui.label("НАГРАДА КОМАНДОВАНИЯ", 19 if mobile else 25, Ui.C_GREEN, "bold")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Ui.label("Командование выделило заставе улучшение. Выберите одно — оно останется до конца кампании.", 12.5 if mobile else 14, Ui.C_INK_SOFT, "italic", true)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	for key in state.reward_options:
		var up: Dictionary = GameData.UPGRADES.get(str(key), {})
		if up.is_empty():
			continue
		var card := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_SOFT, 1, 10)
		var cv := _vbox(4)
		card.add_child(cv)
		cv.add_child(Ui.label(str(up.name), 14.5, Ui.C_GREEN, "bold", true))
		cv.add_child(Ui.label(str(up.desc), 12.5 if mobile else 13, Ui.C_INK, "body", true))
		var b := Ui.button("ВЫБРАТЬ: " + str(up.short).to_upper(), "primary", 13, 36)
		b.pressed.connect(_on_reward_chosen.bind(str(key)))
		cv.add_child(b)
		v.add_child(card)
	_set_modal(p, "reward")


func _on_reward_chosen(key: String) -> void:
	if overlay_kind != "reward":
		return
	_hide_modal()
	state.apply_upgrade(key)
	Sfx.play("good")
	_continue_after_debrief()


func _show_end() -> void:
	# итоги кампании записываются в «Книгу службы» один раз
	if not state.medals_recorded:
		state.medals_recorded = true
		state.earned_medals = ServiceBook.finish_campaign(state)
	var p := Ui.panel(Ui.C_PAPER, Ui.C_INK, 2, 16 if mobile else 28)
	p.custom_minimum_size = Vector2(_modal_w(800), 0)
	var v := _vbox(6 if mobile else 8)
	p.add_child(v)
	var title := Ui.label("ИТОГОВАЯ ОЦЕНКА СЛУЖБЫ", 20 if mobile else 28, Ui.C_GREEN, "bold")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Ui.label("12-я пограничная застава «Рассвет» · осень 1985 года", 12 if mobile else 14, Ui.C_INK_SOFT, "italic", mobile)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(Ui.hline(Ui.C_INK_SOFT))
	var score := Ui.label("%d" % int(round(state.rating)), 50 if mobile else 64, Ui.rating_color(state.rating).darkened(0.35), "bold")
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(score)
	var word := Ui.label(Ui.rating_word(state.rating), 19 if mobile else 24, Ui.rating_color(state.rating).darkened(0.35), "bold")
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(word)
	var verdict: String = ""
	if state.rating >= 80.0:
		verdict = "Комендатура оценила службу на «отлично». Застава «Рассвет» — пример для всего отряда. Вам объявлена благодарность и предложено досрочное повышение."
	elif state.rating >= 62.0:
		verdict = "Служба организована грамотно. Отдельные промахи не меняют общей картины: участок под надёжной охраной, а вы заслужили доброе слово начальства."
	elif state.rating >= 42.0:
		verdict = "Задача выполнена удовлетворительно. Комендатура отметила слабую работу по отдельным направлениям и потребовала сделать выводы."
	else:
		verdict = "Служба признана неудовлетворительной. Впереди серьёзный разбор в отряде и, возможно, снятие с должности. Но граница ждёт — и у вас есть шанс всё исправить."
	var vl := Ui.label(verdict, 14 if mobile else 15, Ui.C_INK, "body", true)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vl.add_theme_constant_override("line_spacing", 2 if mobile else 3)
	v.add_child(vl)
	v.add_child(Ui.gap(2))
	v.add_child(Ui.hline(Ui.C_INK_FAINT))
	var st: Dictionary = state.stats
	var rows: Array = [
		["Суток на заставе", "%d" % GameData.DAYS],
		["Сложность", state.difficulty_name()],
		["Задержано нарушителей", "%d" % int(st.get("detained", 0))],
		["Задержано автомобилей", "%d" % int(st.get("cars", 0))],
		["Упущено нарушителей", "%d" % int(st.get("escaped", 0))],
		["Изъято контрабанды", "%d руб." % int(st.get("contraband_rub", 0))],
		["Изъято наркотиков", "%.1f кг" % float(st.get("drugs_kg", 0.0))],
		["Изъято у браконьеров", "%.0f кг рыбы" % float(st.get("fish_kg", 0.0))],
		["Ранено / погибло", "%d / %d" % [int(st.get("wounded", 0)), int(st.get("killed", 0))]],
		["Приказов дня выполнено", "%d из %d" % [int(st.get("order_done_days", 0)), GameData.DAYS]],
		["Ложных выездов по тревоге", "%d" % int(st.get("false_searches", 0))],
	]
	if not state.upgrades.is_empty():
		var ups: Array = []
		for k in state.upgrades:
			ups.append(str(GameData.UPGRADES[k].short))
		rows.append(["Улучшения заставы", ", ".join(ups)])
	var rfs: int = 13 if mobile else 14
	for row in rows:
		var h := _hbox(8)
		var k := Ui.label(row[0], rfs, Ui.C_INK_SOFT, "body", true)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(k)
		var kl := Ui.label(row[1], rfs, Ui.C_INK, "bold")
		kl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(kl)
		v.add_child(h)
	# итоги для «Книги службы»: новые медали и лучший результат
	if not state.earned_medals.is_empty():
		var mnames: Array = []
		for mid in state.earned_medals:
			var mi: Dictionary = ServiceBook.medal_info(str(mid))
			if not mi.is_empty():
				mnames.append("★ " + str(mi.name))
		var ml := Ui.label("Новые медали: " + ", ".join(mnames), 12.5 if mobile else 13.5, Ui.C_GOLD_DARK, "bold", true)
		ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(ml)
	if ServiceBook.campaigns > 0:
		var career_line: String = "Книга службы: лучший результат %d (%s) · медалей %d из %d" % [int(round(ServiceBook.best_rating)), ServiceBook.word_for_rating(ServiceBook.best_rating), ServiceBook.medal_count(), GameData.MEDAL_ORDER.size()]
		var cl := Ui.label(career_line, 11.5 if mobile else 12, Ui.C_INK_SOFT, "italic", true)
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(cl)
	v.add_child(Ui.gap(2 if mobile else 4))
	var bh := _hbox(8)
	var bnew := Ui.button("НОВАЯ КАМПАНИЯ", "primary", 16 if mobile else 17, 46)
	bnew.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bnew.pressed.connect(_on_new_campaign)
	bh.add_child(bnew)
	var bexit := Ui.button("ВЫХОД", "ghost", 15 if mobile else 16, 46)
	bexit.custom_minimum_size.x = 110 if mobile else 150
	bexit.pressed.connect(_on_exit_pressed)
	bh.add_child(bexit)
	v.add_child(bh)
	_set_modal(p, "end")


func _on_new_campaign() -> void:
	_hide_modal()
	state.start_campaign()
	ServiceBook.last_difficulty = state.difficulty
	ServiceBook.save_book()
	state.save_game("auto")
	current_view = "planning"
	selected_plan_id = -1
	_reset_scroll = true
	editing_clear()
	_alert_sig_reset()
	map_view.editor = {}
	map_view.refresh()
	_do_refresh()


func _on_exit_pressed() -> void:
	get_tree().quit()


# ====================================================================== ОБНОВЛЕНИЕ ИНТЕРФЕЙСА

func request_refresh() -> void:
	if refresh_queued:
		return
	refresh_queued = true
	_do_refresh.call_deferred()


func _do_refresh() -> void:
	refresh_queued = false
	if state == null:
		return
	_update_mobile_layout()
	_refresh_topbar()
	if state.mode == "planning" and current_view == "planning":
		map_view.editor = {}
		map_view.selected_plan_id = selected_plan_id
		_build_planning()
	elif state.mode == "planning" and current_view == "editor":
		map_view.selected_plan_id = -1
		_refresh_editor_map_preview()
		_build_editor()
	elif state.mode == "execution" and current_view == "execution":
		map_view.editor = {}
		map_view.selected_plan_id = selected_plan_id
		_refresh_execution()
	_refresh_alert_overlay()
	_sync_event_modal()
	map_view.queue_redraw()


func _refresh_topbar() -> void:
	var m: String = state.mode
	if m in ["execution", "debrief"]:
		lbl_clock.text = state.clock_str()
	else:
		lbl_clock.text = "06:00"
	var phase: String = ""
	if mobile:
		match m:
			"intro":
				phase = "ОЖИДАНИЕ"
			"planning":
				phase = "ПЛАН · %d/%d" % [state.day, GameData.DAYS]
			"execution":
				phase = ("НОЧЬ" if state.is_night() else "СВЕТЛО") + " · %d/%d" % [state.day, GameData.DAYS]
			"debrief":
				phase = "РАЗБОР · %d/%d" % [state.day, GameData.DAYS]
			"end":
				phase = "СЛУЖБА ОКОНЧЕНА"
	else:
		match m:
			"intro":
				phase = "ОЖИДАНИЕ"
			"planning":
				phase = "ПЛАНИРОВАНИЕ · ДЕНЬ %d/%d" % [state.day, GameData.DAYS]
			"execution":
				phase = ("ТЁМНОЕ ВРЕМЯ" if state.is_night() else "СВЕТЛОЕ ВРЕМЯ") + " · ДЕНЬ %d/%d" % [state.day, GameData.DAYS]
			"debrief":
				phase = "РАЗБОР СУТОК · ДЕНЬ %d" % state.day
			"end":
				phase = "СЛУЖБА ОКОНЧЕНА"
	lbl_phase.text = phase
	if m == "intro":
		lbl_weather.text = "Осень 1985 года"
	else:
		var wi: Dictionary = state.weather_info()
		lbl_weather.text = "Погода: %s · %s" % [wi.name, GameData.date_text(state.day)]
	if mobile:
		lbl_rating.text = "%d" % int(round(state.rating))
	else:
		lbl_rating.text = "%d · %s" % [int(round(state.rating)), Ui.rating_word(state.rating)]
	lbl_rating.add_theme_color_override("font_color", Ui.rating_color(state.rating))
	# кнопки скорости
	speed_box.visible = (m == "execution")
	if m == "execution":
		for v in speed_btns.keys():
			var active: bool = int(v) == state.speed
			var want: String = "dark_on" if active else "dark"
			if _speed_styles.get(v, "") != want:
				_speed_styles[v] = want
				Ui.style_button(speed_btns[v], want)


func _refresh_alert_overlay() -> void:
	if state.mode != "execution" or current_view != "execution":
		alert_overlay.visible = false
		_alert_ov_sig = ""
		return
	var ua: Array = state.unhandled_alerts()
	if ua.is_empty():
		alert_overlay.visible = false
		_alert_ov_sig = ""
		return
	var a: Dictionary = ua[ua.size() - 1]
	var resp: Array = _ordered_responders(a)
	var rs: Array = []
	for p in resp:
		rs.append(int(p.id))
	var sig: String = "%d|%s|%s|%s" % [int(a.id), str(a.handled), str(rs), str(a.text)]
	if sig == _alert_ov_sig and alert_overlay.visible:
		return
	_alert_ov_sig = sig
	Ui.clear(alert_overlay_box)
	if mobile:
		# на телефоне — компактная тревожная полоса поверх карты, кнопки — в карточке панели ниже
		var mh := _hbox(6)
		mh.add_child(Ui.label("ТРЕВОГА · " + str(a.clock), 12.5, Ui.C_RED, "mono"))
		var mt := Ui.label(str(a.title), 14, Ui.C_RED_DARK, "bold")
		mt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mt.clip_text = true
		mh.add_child(mt)
		alert_overlay_box.add_child(mh)
		var msub := Ui.label(str(a.text), 12.5, Ui.C_INK, "body")
		msub.clip_text = true
		msub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		alert_overlay_box.add_child(msub)
		var mhint := Ui.label("Игра на паузе. Направьте наряд в панели ниже или закройте донесение.", 11, Ui.C_INK_SOFT, "italic")
		mhint.clip_text = true
		mhint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		alert_overlay_box.add_child(mhint)
		alert_overlay.visible = true
		right_scroll.set_deferred("scroll_vertical", 0)
		return
	var hh := _hbox(8)
	hh.add_child(Ui.label("ТРЕВОГА · " + str(a.clock), 13, Ui.C_RED, "mono"))
	var tl := Ui.label(str(a.title), 15, Ui.C_RED_DARK, "bold")
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hh.add_child(tl)
	alert_overlay_box.add_child(hh)
	alert_overlay_box.add_child(Ui.label(str(a.text), 14, Ui.C_INK, "body", true))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	alert_overlay_box.add_child(flow)
	_fill_responder_buttons(a, flow, true)
	if mobile:
		var tip_m := Ui.label("Игра на паузе. Направьте наряд или закройте донесение, затем выберите скорость хода вверху.", 11, Ui.C_INK_SOFT, "italic", true)
		alert_overlay_box.add_child(tip_m)
	else:
		var tip := Ui.label("Игра на паузе. Направьте наряд — или выберите наряд на карте и кликните точку. ПРОБЕЛ — продолжить.", 11, Ui.C_INK_SOFT, "italic", true)
		alert_overlay_box.add_child(tip)
	alert_overlay.visible = true


func _on_alert_overlay_input(event: InputEvent) -> void:
	if not mobile:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# касание по тревожной полосе — показать карточку донесения в панели
		right_scroll.set_deferred("scroll_vertical", 0)


func _ordered_responders(a: Dictionary) -> Array:
	if a.kind == "escape":
		return []
	var resp: Array = state.find_responders(a)
	var v: Dictionary = state.violator_by_id(int(a.violator_id)) if int(a.violator_id) >= 0 else {}
	var out: Array = []
	if a.kind == "visual" and not v.is_empty() and v.type == "armed":
		for p in resp:
			if p.type == "reserve":
				out.append(p)
				break
		for p in resp:
			if p.type != "reserve":
				out.append(p)
				break
	else:
		for p in resp:
			if p.type != "reserve":
				out.append(p)
				break
		for p in resp:
			if p.type == "reserve" and not out.has(p):
				out.append(p)
				break
		if out.is_empty() and not resp.is_empty():
			out.append(resp[0])
	return out


func _fill_responder_buttons(a: Dictionary, box: Container, compact: bool) -> void:
	if a.kind == "escape":
		var ok := Ui.button("ПРИНЯТО", "primary" if compact else "soft", 13, 32)
		ok.pressed.connect(_on_alert_dismiss.bind(int(a.id)))
		box.add_child(ok)
		return
	var list: Array = _ordered_responders(a)
	var v: Dictionary = state.violator_by_id(int(a.violator_id)) if int(a.violator_id) >= 0 else {}
	for i in range(list.size()):
		var p: Dictionary = list[i]
		var label: String = ("РЕЗЕРВ: " + str(p.label)) if p.type == "reserve" else ("НАПРАВИТЬ: " + str(p.label))
		if p.type == "reserve" and i > 0:
			label = "РЕЗЕРВ: " + str(p.label)
		if a.kind == "trace" and bool(a.get("track_ok", false)) and p.type != "boat" and not (v.type == "armed" and p.type != "reserve"):
			label = "ИДТИ ПО СЛЕДУ: " + str(p.label)
		elif a.kind == "visual" and not v.is_empty() and v.type == "armed" and p.type != "reserve":
			label = "АТАКОВАТЬ: " + str(p.label)
		var b := Ui.button(label, "primary" if i == 0 else "soft", 13, 34)
		b.pressed.connect(_on_alert_dispatch.bind(int(a.id), int(p.id)))
		box.add_child(b)
	if list.is_empty():
		var nl := Ui.label("Свободных нарядов для выдвижения нет. Можно направить наряд вручную с карты.", 12, Ui.C_INK_SOFT, "italic", true)
		box.add_child(nl)
	if compact:
		var cl := Ui.button("ЗАКРЫТЬ", "ghost", 12, 32)
		cl.pressed.connect(_on_alert_dismiss.bind(int(a.id)))
		box.add_child(cl)


func _on_alert_dispatch(aid: int, pid: int) -> void:
	var a: Dictionary = state.alert_by_id(aid)
	if a.is_empty() or a.handled:
		return
	var ok: bool = state.dispatch_plan(pid, a)
	if ok:
		selected_plan_id = pid
		_move_armed = false
		_alert_ov_sig = ""
		_exec_sig_last = ""
		if state.tutorial_step == 4:
			state.tutorial_step = 5
	request_refresh()


func _on_alert_dismiss(aid: int) -> void:
	var a: Dictionary = state.alert_by_id(aid)
	if a.is_empty():
		return
	a.handled = true
	_alert_ov_sig = ""
	_exec_sig_last = ""
	if state.tutorial_step == 4:
		state.tutorial_step = 5
	request_refresh()


func _on_speed_pressed(v: int) -> void:
	if state.mode != "execution":
		return
	state.speed = v
	if v > 0:
		last_speed = v
	request_refresh()


func _toggle_pause() -> void:
	if state.mode != "execution":
		return
	if state.speed > 0:
		last_speed = state.speed
		state.speed = 0
		if overlay_kind == "":
			state.save_game("auto")
	else:
		state.speed = last_speed if last_speed > 0 else 4
	request_refresh()


# ====================================================================== ПЛАНИРОВАНИЕ

func _build_planning() -> void:
	var sv: int = 0 if _reset_scroll else right_scroll.scroll_vertical
	_reset_scroll = false
	Ui.clear(right_header)
	Ui.clear(right_content)
	Ui.clear(right_footer)

	# заголовок
	var h := _hbox(8)
	h.add_child(Ui.label("ПЛАН ОХРАНЫ", 21, Ui.C_GREEN, "bold"))
	h.add_child(Ui.spacer(true))
	var secret := Ui.label("СЕКРЕТНО", 11, Ui.C_RED, "mono")
	secret.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(secret)
	right_header.add_child(h)
	var day_sub: String = "День %d из %d · %s" % [state.day, GameData.DAYS, GameData.date_text(state.day)]
	if state.difficulty != "normal":
		day_sub += " · сложность «%s»" % str(GameData.DIFFICULTIES[state.difficulty].short)
	right_header.add_child(Ui.label(day_sub, 12, Ui.C_INK_SOFT, "body"))
	if not state.upgrades.is_empty():
		var ups: Array = []
		for k in state.upgrades:
			ups.append(str(GameData.UPGRADES[k].short))
		right_header.add_child(Ui.label("Улучшения заставы: " + ", ".join(ups), 11, C_GREEN_DARKEN, "mono", true))
	# кнопка начала суток — в закреплённой шапке панели: не прокручивается и не смещается
	var btn_start := Ui.button("НАЧАТЬ СУТКИ", "gold", 19 if mobile else 20, 46 if mobile else 48)
	btn_start.pressed.connect(_on_start_day_pressed)
	right_header.add_child(btn_start)
	var tip := Ui.label("После начала суток план изменить нельзя. Тревоги ставят игру на паузу.", 10.5 if mobile else 11, Ui.C_INK_SOFT, "italic")
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_header.add_child(tip)
	right_header.add_child(Ui.hline(Ui.C_INK_SOFT))

	# обучение (первая кампания)
	if state.tutorial_step >= 1 and state.tutorial_step <= 3:
		right_content.add_child(_tutorial_panel())

	# боевой приказ
	var brief := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_SOFT, 1, 10)
	var bv := _vbox(4)
	brief.add_child(bv)
	bv.add_child(Ui.label("БОЕВОЙ ПРИКАЗ НА СУТКИ", 11, Ui.C_RED, "mono"))
	bv.add_child(Ui.label(state.order_text, 13.5, Ui.C_INK, "body", true))
	bv.add_child(Ui.hline(Ui.C_INK_FAINT))
	bv.add_child(Ui.label("ДАННЫЕ РАЗВЕДКИ", 10.5, Ui.C_INK_SOFT, "mono"))
	bv.add_child(Ui.label(state.hint_text, 13, Ui.C_INK, "body", true))
	bv.add_child(Ui.label("ПОГОДА", 10.5, Ui.C_INK_SOFT, "mono"))
	var wi: Dictionary = state.weather_info()
	bv.add_child(Ui.label("%s. %s" % [wi.name, wi.hint], 12.5, Ui.C_INK_SOFT, "body", true))
	if not state.events_today.is_empty():
		bv.add_child(Ui.hline(Ui.C_INK_FAINT))
		bv.add_child(Ui.label("СОБЫТИЯ ДНЯ", 10.5, Ui.C_INK_SOFT, "mono"))
		for ev in state.events_today:
			var ec: Color = Ui.C_INK
			match str(ev.get("kind", "")):
				"bad":
					ec = Ui.C_RED_DARK
				"good":
					ec = C_GREEN_DARKEN
				"warn":
					ec = Ui.C_GOLD_DARK
			bv.add_child(Ui.label("• " + str(ev.get("text", "")), 12.5, ec, "body", true))
	if not state.daily_task.is_empty():
		bv.add_child(Ui.hline(Ui.C_INK_FAINT))
		bv.add_child(Ui.label("ЗАДАЧА ДНЯ", 10.5, Ui.C_INK_SOFT, "mono"))
		bv.add_child(Ui.label("%s Награда: +%d к оценке, штрафа за невыполнение нет." % [str(state.daily_task.get("text", "")), int(state.daily_task.get("bonus", 0))], 12.5, Ui.C_GOLD_DARK, "bold", true))
	right_content.add_child(brief)

	# наряды
	var people_busy := 0
	for p in state.plans:
		people_busy += state.plan_people_count(p)
	var ph := _hbox(6)
	ph.add_child(Ui.label("НАРЯДЫ НА СУТКИ (%d)" % state.plans.size(), 13, Ui.C_INK, "bold"))
	ph.add_child(Ui.spacer(true))
	ph.add_child(Ui.label("задействовано: %d из %d" % [people_busy, state.soldiers.size()], 11.5, Ui.C_INK_SOFT, "mono"))
	right_content.add_child(ph)
	if state.plans.is_empty():
		var empty := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_FAINT, 1, 10)
		var el := Ui.label("Наряды не назначены. Нажмите «Сформировать наряд», чтобы поставить дозор, секрет, КПП, лодочный дозор или тревожную группу.", 12.5, Ui.C_INK_SOFT, "italic", true)
		empty.add_child(el)
		right_content.add_child(empty)
	for p in state.plans:
		right_content.add_child(_plan_card(p))
	var btn_add := Ui.button("+ СФОРМИРОВАТЬ НАРЯД", "green_soft", 15, 38)
	btn_add.pressed.connect(_on_add_plan_pressed)
	right_content.add_child(btn_add)

	# застава и хозяйственные работы на сутки
	right_content.add_child(Ui.hline(Ui.C_INK_FAINT))
	var oh := _hbox(6)
	oh.add_child(Ui.label("ЗАСТАВА И РАБОТЫ", 14, Ui.C_INK, "bold"))
	oh.add_child(Ui.spacer(true))
	oh.add_child(Ui.label("занимают людей на свои часы", 10.5, Ui.C_INK_SOFT, "italic"))
	right_content.add_child(oh)
	var st_panel := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_FAINT, 1, 8)
	var st_v := _vbox(4)
	st_panel.add_child(st_v)
	st_v.add_child(_meter_row("КСП · вспахана", state.ksp_fresh, "профиль %d%% · следы %s" % [int(round(state.ksp_profile)), "читаются" if state.ksp_fresh >= 35.0 else "не остаются"]))
	st_v.add_child(_meter_row("УАЗ", state.uaz_cond, "запчасти: %d · %s" % [state.parts, "в норме" if state.uaz_cond >= 40.0 else "риск поломки"]))
	st_v.add_child(_meter_row("Моторная лодка", state.boat_cond, "в норме" if state.boat_cond >= 40.0 else "риск поломки"))
	st_v.add_child(_meter_row("Рубеж прикрытия", state.line_ready, "готовность"))
	st_v.add_child(_meter_row("Мораль личного состава", state.outpost_morale(), ""))
	right_content.add_child(st_panel)
	for wkind in GameData.WORK_ORDER:
		right_content.add_child(_work_row(str(wkind)))

	right_content.add_child(Ui.hline(Ui.C_INK_FAINT))
	# личный состав: командиры и бойцы отдельными группами, каждый — одной широкой строкой-карточкой
	var free_n := 0
	for s in state.soldiers:
		if s.status == "ok" and state.soldier_busy_plan(int(s.id)).is_empty():
			free_n += 1
	var sh := _hbox(6)
	sh.add_child(Ui.label("ЛИЧНЫЙ СОСТАВ", 14, Ui.C_INK, "bold"))
	sh.add_child(Ui.spacer(true))
	sh.add_child(Ui.label("свободно: %d из %d" % [free_n, state.soldiers.size()], 11.5, Ui.C_INK_SOFT, "mono"))
	right_content.add_child(sh)
	var legend_row := Ui.label("Командиры (сержанты и офицеры) возглавляют наряды. Бойцы распределяются автоматически: игра выбирает отдохнувших и подходящих по специальности. Цветная полоса слева — специальность; ◆ — черта характера, настр. — мораль (ниже 30% — «уныние»); усталость снижает внимание и боеспособность.", 11.5, Ui.C_INK_SOFT, "italic", true)
	right_content.add_child(legend_row)
	var cmds: Array = []
	var rest: Array = []
	for s in state.soldiers:
		if s.commander:
			cmds.append(s)
		else:
			rest.append(s)
	right_content.add_child(Ui.label("КОМАНДИРЫ · %d" % cmds.size(), 10.5, Ui.C_GOLD_DARK, "mono"))
	for s in cmds:
		right_content.add_child(_soldier_card(s))
	right_content.add_child(Ui.label("БОЙЦЫ · %d" % rest.size(), 10.5, Ui.C_GOLD_DARK, "mono"))
	for s in rest:
		right_content.add_child(_soldier_card(s))
	_schedule_scroll_restore(sv)


## Подсказка пошагового обучения (первая кампания).
func _tutorial_panel() -> Control:
	var step: int = clampi(state.tutorial_step, 1, GameData.TUTORIAL_TOTAL)
	var p := Ui.panel(Ui.C_WARN_SOFT, Ui.C_GOLD_DARK, 2, 9)
	var v := _vbox(4)
	p.add_child(v)
	var h := _hbox(6)
	h.add_child(Ui.label("ОБУЧЕНИЕ · ШАГ %d ИЗ %d" % [step, GameData.TUTORIAL_TOTAL], 10.5, Ui.C_GOLD_DARK, "mono"))
	h.add_child(Ui.spacer(true))
	if mobile:
		var bskip := Ui.button("Пропустить", "ghost", 11, 26)
		bskip.custom_minimum_size.x = 88
		bskip.pressed.connect(_on_tutorial_skip)
		h.add_child(bskip)
	v.add_child(h)
	v.add_child(Ui.label(str(GameData.TUTORIAL_STEPS.get(step, "")), 12.5, Ui.C_INK, "body", true))
	if not mobile:
		var bskip2 := Ui.button("ПРОПУСТИТЬ ОБУЧЕНИЕ", "ghost", 11, 26)
		bskip2.size_flags_horizontal = Control.SIZE_SHRINK_END
		bskip2.pressed.connect(_on_tutorial_skip)
		v.add_child(bskip2)
	return p


func _on_tutorial_skip() -> void:
	state.tutorial_step = -1
	_reset_scroll = false
	request_refresh()


## Восстанавливает прокрутку правой панели после пересборки и подстраховывает её после перерасчёта размеров.
func _schedule_scroll_restore(sv: int) -> void:
	_scroll_restore_token += 1
	var token: int = _scroll_restore_token
	right_scroll.set_deferred("scroll_vertical", sv)
	_apply_scroll_restore(token, sv)


func _apply_scroll_restore(token: int, sv: int) -> void:
	await get_tree().process_frame
	if token != _scroll_restore_token or not is_instance_valid(right_scroll):
		return
	if right_scroll.scroll_vertical < sv:
		right_scroll.scroll_vertical = sv


func _mini_token(p: Dictionary, size: int = 28) -> PanelContainer:
	var tid: Dictionary = GameData.PATROL_TYPES[p.type]
	var t := Ui.panel(tid.color, Ui.C_CREAM, 2, 0)
	t.custom_minimum_size = Vector2(size, size)
	t.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var l := Ui.label(tid.letter, int(size * 0.5), Ui.C_CREAM, "mono")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.add_child(l)
	return t


func _plan_card(p: Dictionary) -> Control:
	var sel: bool = int(p.id) == selected_plan_id
	var card := Ui.panel(Ui.C_GOLD if sel else Ui.C_PAPER_LIGHT, Ui.C_INK if sel else Ui.C_INK_SOFT, 2 if sel else 1, 8)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.gui_input.connect(_on_plan_card_input.bind(int(p.id)))
	var hb := _hbox(8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(hb)
	hb.add_child(_mini_token(p, 30))
	var v := _vbox(1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(v)
	var n := Ui.label(p.label, 14.5, Ui.C_INK, "bold")
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(n)
	var b := Ui.label(state.plan_brief(p), 12, Ui.C_INK, "body", true)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(b)
	var tm := Ui.label(state.plan_time_text(p), 11.5, Ui.C_INK_SOFT, "mono", true)
	tm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tm)
	var btns := _hbox(4)
	btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btns.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var be := Ui.button("Ред.", "ghost", 12, 28)
	be.custom_minimum_size.x = 60 if mobile else 44
	be.tooltip_text = "Редактировать наряд"
	be.pressed.connect(_on_edit_plan_pressed.bind(int(p.id)))
	btns.add_child(be)
	var bd := Ui.button("×", "ghost", 14, 28)
	bd.custom_minimum_size.x = 44 if mobile else 28
	bd.tooltip_text = "Удалить наряд из плана"
	bd.pressed.connect(_on_delete_plan_pressed.bind(int(p.id)))
	btns.add_child(bd)
	hb.add_child(btns)
	return card


func _on_plan_card_input(event: InputEvent, pid: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select_plan_toggle(pid)


func _select_plan_toggle(pid: int) -> void:
	if selected_plan_id == pid:
		selected_plan_id = -1
	else:
		selected_plan_id = pid
	request_refresh()


func _meter_row(title: String, value: float, note: String = "") -> Control:
	var h := _hbox(6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tl := Ui.label(title, 11.5, Ui.C_INK, "bold")
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(tl)
	h.add_child(Ui.spacer(true))
	if note != "":
		var nl := Ui.label(note, 10.5, Ui.C_INK_SOFT, "mono")
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(nl)
	# шкала «наоборот»: высокое состояние — зелёная, низкое — красная
	var bar := FatigueBar.new(100.0 - clampf(value, 0.0, 100.0), 56, 8)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(bar)
	var pl := Ui.label("%d%%" % int(round(value)), 11, Ui.C_INK, "mono")
	pl.custom_minimum_size.x = 38
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(pl)
	return h


func _work_row(kind: String) -> Control:
	var wi: Dictionary = GameData.WORKS.get(kind, {})
	var w: Dictionary = state.work_by_kind(kind)
	var assigned: bool = not w.is_empty()
	var res: Dictionary = {} if assigned else state.can_assign_work(kind)
	var can: bool = assigned or bool(res.get("ok", false))
	var card := Ui.panel(Ui.C_PAPER_LIGHT if assigned else Ui.C_PAPER_DARK, C_GREEN_DARKEN if assigned else Ui.C_INK_FAINT, 1, 6)
	var h := _hbox(8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(h)
	var v := _vbox(1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var trow := _hbox(6)
	trow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trow.add_child(Ui.label(GameData.work_name(kind, state.has_snow_cover()), 12.5, Ui.C_INK, "bold"))
	var win: Array = state._work_window(kind)
	trow.add_child(Ui.label("%s–%s · %d чел." % [state.clock_str(float(win[0])), state.clock_str(float(win[1])), int(wi.get("workers", 2))], 10, Ui.C_INK_SOFT, "mono"))
	v.add_child(trow)
	v.add_child(Ui.label(str(wi.get("desc", "")), 11, Ui.C_INK_SOFT, "body", true))
	if assigned:
		var names: Array = []
		for sid in w.worker_ids:
			names.append(state.soldier_name(int(sid)))
		v.add_child(Ui.label("Назначены: " + ", ".join(names), 11, C_GREEN_DARKEN, "bold", true))
	elif not can:
		v.add_child(Ui.label("Сейчас нельзя: " + str(res.get("reason", "")), 11, Ui.C_RED_DARK, "italic", true))
	var btns := _vbox(0)
	btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if assigned:
		var bc := Ui.button("Отменить", "ghost", 12, 34)
		bc.custom_minimum_size.x = 92
		bc.pressed.connect(_on_work_remove.bind(kind))
		btns.add_child(bc)
	else:
		var ba := Ui.button("Назначить", "green_soft" if can else "ghost", 12, 34)
		ba.custom_minimum_size.x = 92
		ba.disabled = not can
		ba.pressed.connect(_on_work_assign.bind(kind))
		btns.add_child(ba)
	h.add_child(btns)
	return card


func _on_work_assign(kind: String) -> void:
	var res: Dictionary = state.assign_work(kind)
	if not bool(res.get("ok", false)):
		_menu_note = str(res.get("reason", ""))
	_reset_scroll = false
	request_refresh()


func _on_work_remove(kind: String) -> void:
	state.remove_work(kind)
	_reset_scroll = false
	request_refresh()


func _soldier_card(s: Dictionary) -> Control:
	var busy: Dictionary = state.soldier_busy_plan(int(s.id))
	var wounded: bool = s.status == "wounded"
	var killed: bool = s.status == "killed"
	var free_now: bool = s.status == "ok" and busy.is_empty()
	var bg: Color = Ui.C_PAPER_LIGHT if free_now else Ui.C_PAPER_DARK
	if killed:
		bg = Color(0.78, 0.74, 0.66, 1.0)
	var bcol: Color = Ui.C_INK_FAINT if free_now else Ui.C_INK_SOFT
	var card := Ui.panel(bg, bcol, 1, 6)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var tr_info: Dictionary = GameData.TRAITS.get(str(s.get("trait", "")), {})
	var tip: String = "%s %s %s\n%s\nОпыт %d · Внимание %d · Физподготовка %d · Боевая подготовка %d\nУсталость: %d%% · Мораль: %d%%" % [s.rank, s.surname, s.initials, s.role, int(s.exp), int(s.att), int(s.fit), int(s.combat), int(round(float(s.fatigue))), int(round(float(s.get("morale", 60.0))))]
	if not tr_info.is_empty():
		tip += "\nЧерта «%s»: %s" % [str(tr_info.name), str(tr_info.desc)]
	if not busy.is_empty():
		tip += "\nЗанят: " + str(busy.label)
	card.tooltip_text = tip
	var outer := _hbox(7)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(outer)
	# цветная полоса слева: специальность (у командиров — красная)
	var accent := ColorRect.new()
	accent.color = Ui.C_RED_DARK if s.commander else GameData.SPEC_COLORS.get(s.spec, Ui.C_INK_FAINT)
	accent.custom_minimum_size = Vector2(4, 0)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(accent)
	var v := _vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(v)
	# строка 1: звание, фамилия, инициалы … статус
	var nh := _hbox(6)
	nh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := Ui.label("%s %s %s" % [s.rank_short, s.surname, s.initials], 13.5, Ui.C_INK if not killed else Ui.C_INK_SOFT, "bold")
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nh.add_child(nm)
	if s.commander:
		var cl := Ui.label("ком.", 10, Ui.C_RED_DARK, "mono")
		cl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nh.add_child(cl)
	nh.add_child(Ui.spacer(true))
	var st_txt: String = "свободен"
	var st_col: Color = C_GREEN_DARKEN
	if killed:
		st_txt = "погиб"
		st_col = Ui.C_RED_DARK
	elif wounded:
		st_txt = "госпиталь, %d сут." % int(s.wound_days)
		st_col = Ui.C_RED_DARK
	elif not busy.is_empty():
		st_txt = "занят · %s" % str(busy.label)
		st_col = Ui.C_INK_SOFT
	var stl := Ui.label(st_txt, 11.5, st_col, "bold")
	stl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nh.add_child(stl)
	v.add_child(nh)
	# строка 2: должность/специальность … шкала усталости
	var rh := _hbox(6)
	rh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sp_col: Color = GameData.SPEC_COLORS.get(s.spec, Ui.C_INK_SOFT)
	var rl := Ui.label(str(s.role), 11.5, sp_col if not killed else Ui.C_INK_SOFT, "bold")
	rl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rl.clip_text = true
	rh.add_child(rl)
	var bar := FatigueBar.new(float(s.fatigue), 54, 8)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rh.add_child(bar)
	var mor: float = float(s.get("morale", 60.0))
	var mor_col: Color = Ui.C_INK_SOFT
	if mor < 30.0:
		mor_col = Ui.C_RED_DARK
	elif mor < 45.0:
		mor_col = Ui.C_GOLD_DARK
	var fl := Ui.label("уст. %d%% · настр. %d%%" % [int(round(float(s.fatigue))), int(round(mor))], 10.5, mor_col, "mono")
	fl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rh.add_child(fl)
	v.add_child(rh)
	# строка 3: черта характера, «уныние» и навыки
	var st3 := _hbox(6)
	st3.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tr_key: String = str(s.get("trait", ""))
	if tr_key != "":
		var tr_lbl := Ui.label("◆ " + GameData.trait_name(tr_key), 10.5, Ui.C_GOLD_DARK, "bold")
		tr_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		st3.add_child(tr_lbl)
	if mor < 30.0 and not killed and s.status == "ok":
		var un_lbl := Ui.label("уныние", 10.5, Ui.C_RED_DARK, "bold")
		un_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		st3.add_child(un_lbl)
	var stats_txt: String = "опыт %d · внимание %d · физподготовка %d · боевая %d" % [int(s.exp), int(s.att), int(s.fit), int(s.combat)]
	var sl := Ui.label(stats_txt, 11, Ui.C_INK_SOFT, "body")
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sl.clip_text = true
	st3.add_child(sl)
	v.add_child(st3)
	return card


const C_GREEN_DARKEN := Color(0.17, 0.36, 0.19, 1.0)


func _on_arm_move_pressed() -> void:
	_move_armed = not _move_armed
	_exec_sig_last = ""
	request_refresh()


func _on_add_plan_pressed() -> void:
	_open_editor(-1)


func _on_edit_plan_pressed(pid: int) -> void:
	_open_editor(pid)


func _on_delete_plan_pressed(pid: int) -> void:
	state.delete_plan(pid)
	if selected_plan_id == pid:
		selected_plan_id = -1
	_reset_scroll = false
	request_refresh()


func _on_start_day_pressed() -> void:
	if state.mode != "planning":
		return
	if state.tutorial_step == 3:
		state.tutorial_step = 4
	state.start_day()
	state.save_game("auto")
	Sfx.play("start", -4.0)
	current_view = "execution"
	selected_plan_id = -1
	_move_armed = false
	editing_clear()
	_alert_sig_reset()
	state.speed = last_speed if last_speed > 0 else 4
	_setup_execution_ui()
	map_view.selected_plan_id = -1
	map_view.editor = {}
	refresh_timer = 0.0
	_do_refresh()


func editing_clear() -> void:
	editor = {}
	editor_ui = {}


# ====================================================================== РЕДАКТОР НАРЯДА

func _default_editor(type: String) -> Dictionary:
	var t: Dictionary = GameData.PATROL_TYPES[type]
	var e := {"existing_id": -1, "type": type, "points": [], "start": float(t.start_def), "duration": float(t.dur_def), "commander_id": -1, "note": ""}
	if type == "reserve":
		e.start = 0.0
		e.duration = 0.0
	return e


func _open_editor(pid: int) -> void:
	if state.mode != "planning":
		return
	if pid >= 0:
		var p: Dictionary = state.plan_by_id(pid)
		if p.is_empty():
			return
		editor = {"existing_id": pid, "type": p.type, "points": p.points.duplicate(), "start": float(p.start), "duration": float(p.duration), "commander_id": int(p.commander_id), "note": ""}
		# командир будет перепроверен на свободность с исключением самого наряда
	else:
		editor = _default_editor("foot")
	selected_plan_id = -1
	current_view = "editor"
	_reset_scroll = true
	map_view.selected_plan_id = -1
	request_refresh()


func _close_editor() -> void:
	editor = {}
	editor_ui = {}
	current_view = "planning"
	_reset_scroll = false
	map_view.editor = {}
	request_refresh()


func _editor_set_type(type: String) -> void:
	if editor.type == type:
		return
	var keep_existing: int = int(editor.existing_id)
	editor = _default_editor(type)
	editor.existing_id = keep_existing
	_reset_scroll = false
	request_refresh()


func _editor_adj_start(delta_min: float) -> void:
	if editor.type == "reserve":
		return
	var dur: float = float(editor.duration)
	var max_start: float = maxf(0.0, 1440.0 - dur)
	var ns: float = clampf(float(editor.start) + delta_min, 0.0, max_start)
	if is_equal_approx(ns, float(editor.start)):
		if delta_min < 0.0:
			editor.note = "Раньше 06:00 сутки не начинаются."
		else:
			editor.note = "Смена должна закончиться до 06:00."
	else:
		editor.start = ns
		editor.note = ""
	# обновляем редактор на месте — прокрутка панели сохраняется
	_update_editor_dynamic()


func _editor_adj_dur(delta_min: float) -> void:
	var t: Dictionary = GameData.PATROL_TYPES[editor.type]
	if editor.type == "reserve":
		return
	var max_dur: float = minf(float(t.dur_max), 1440.0 - float(editor.start))
	if delta_min > 0.0:
		if float(editor.duration) >= max_dur - 0.5:
			editor.note = "Смена должна закончиться до 06:00 — сдвиньте начало раньше."
			_update_editor_dynamic()
			return
	elif delta_min < 0.0:
		if float(editor.duration) <= float(t.dur_min) + 0.5:
			editor.note = "Минимальная продолжительность смены — %s." % GameData.hours_text(float(t.dur_min))
			_update_editor_dynamic()
			return
	var nd: float = clampf(float(editor.duration) + delta_min, float(t.dur_min), max_dur)
	if is_equal_approx(nd, float(editor.duration)):
		editor.note = "Дальше увеличить смену нельзя."
	else:
		editor.duration = nd
		editor.note = ""
	_update_editor_dynamic()


func _editor_undo_point() -> void:
	var pts: Array = editor.points
	if pts.is_empty():
		return
	if editor.type in ["secret", "kpp"]:
		editor.points = []
	else:
		pts.pop_back()
	editor.note = ""
	_update_editor_dynamic()


func _editor_clear_points() -> void:
	editor.points = []
	editor.note = ""
	_update_editor_dynamic()


func _editor_map_click(tile: Vector2) -> void:
	var type: String = editor.type
	if type == "reserve":
		return
	editor.note = ""
	if type == "boat":
		if state.map.dist_to_river(tile) > 2.4:
			editor.note = "Лодочный дозор ходит только по руслу реки (правый край карты)."
		else:
			var s: float = state.map.river_project(tile)
			var rp: Vector2 = state.map.river_pos(s)
			if editor.points.size() > 0 and (editor.points[editor.points.size() - 1] as Vector2).distance_to(rp) < 0.4:
				return
			if editor.points.size() >= GameState.ROUTE_POINT_MAX:
				editor.note = "Достигнут предел точек маршрута (6)."
			else:
				editor.points.append(rp)
	elif type in ["foot", "mobile", "secret", "kpp"]:
		# привязка к клеткам: куда бы ни пришёлся клик, точка ставится в центр клетки
		var cell: Vector2 = MapData.snap_cell(tile)
		if type in ["foot", "mobile"]:
			if not state._valid_ground_point(cell):
				editor.note = "Точка должна быть на суше, южнее линии границы."
			elif not state.is_reachable_point(cell):
				editor.note = "За рекой наряд не пройдёт — выберите клетку на нашем (западном) берегу."
			elif type == "mobile" and state.map.dist_to_road(cell) > 1.0:
				editor.note = "Мобильный дозор идёт по дорогам — выберите клетку не дальше 1 км от тракта."
			elif editor.points.size() >= GameState.ROUTE_POINT_MAX:
				editor.note = "Не более 6 точек маршрута."
			elif editor.points.size() > 0 and (editor.points[editor.points.size() - 1] as Vector2) == cell:
				editor.note = "Эта клетка уже последняя в маршруте — выберите другую."
			else:
				editor.points.append(cell)
		elif type == "secret":
			if not state._valid_ground_point(cell):
				editor.note = "Точка должна быть на суше, южнее линии границы."
			elif not state.is_reachable_point(cell):
				editor.note = "За рекой секрет не поставить — выберите клетку на нашем берегу."
			else:
				editor.points = [cell]
		elif type == "kpp":
			if not state._valid_ground_point(cell):
				editor.note = "КПП ставится на суше."
			elif state.map.dist_to_road(cell) > 0.95:
				editor.note = "КПП размещается только у дороги (не далее 1 км от тракта)."
			elif not state.is_reachable_point(cell):
				editor.note = "За рекой КПП не поставить — выберите клетку у дороги на нашем берегу."
			else:
				editor.points = [cell]
	_update_editor_dynamic()


func _refresh_editor_map_preview() -> void:
	var type: String = editor.get("type", "foot")
	var pts: Array = editor.get("points", [])
	var info: Dictionary = {"path": [], "raid_time": 0.0}
	var valid_pts: bool = true
	if type != "reserve" and not pts.is_empty():
		info = state.compute_route_info(type, pts)
		for pt in pts:
			if type == "boat":
				if not state._valid_boat_point(pt):
					valid_pts = false
			elif not state._valid_ground_point(pt):
				valid_pts = false
			elif not state.is_reachable_point(pt):
				valid_pts = false
			elif type == "mobile" and state.map.dist_to_road(pt) > 1.0:
				valid_pts = false
		if type == "kpp" and pts.size() == 1 and state.map.dist_to_road(pts[0]) > 0.95:
			valid_pts = false
	map_view.editor = {"type": type, "points": pts, "route_path": info.path, "valid_points": valid_pts}


func _on_type_pressed(type: String) -> void:
	_editor_set_type(type)


func _on_editor_start(delta_min: float) -> void:
	_editor_adj_start(delta_min)


func _on_editor_dur(delta_min: float) -> void:
	_editor_adj_dur(delta_min)


func _on_editor_undo() -> void:
	_editor_undo_point()


func _on_editor_clear() -> void:
	_editor_clear_points()


func _on_editor_cancel() -> void:
	_close_editor()


func _on_editor_commander_selected(idx: int) -> void:
	var ids: Array = editor_ui.get("cmd_ids", [])
	if idx >= 0 and idx < ids.size():
		editor.commander_id = int(ids[idx])
	_update_editor_dynamic()


func _on_editor_save() -> void:
	var draft: Dictionary = state.compute_plan_draft(editor.type, editor.points, float(editor.start), float(editor.duration), int(editor.commander_id), int(editor.existing_id))
	if draft.errors.size() > 0:
		editor.note = str(draft.errors[0])
		_update_editor_dynamic()
		return
	var res: Dictionary = state.save_plan(int(editor.existing_id), editor.type, editor.points, float(editor.start), float(editor.duration), int(editor.commander_id))
	if res.errors.size() > 0:
		editor.note = str(res.errors[0])
		_update_editor_dynamic()
		return
	# шаги обучения: первый наряд → 2, второй наряд → 3
	if state.tutorial_step == 1:
		state.tutorial_step = 2
	if state.tutorial_step == 2 and state.plans.size() >= 2:
		state.tutorial_step = 3
	editor = {}
	editor_ui = {}
	current_view = "planning"
	_reset_scroll = false
	map_view.editor = {}
	request_refresh()


func _editor_info_text(type: String, pts: Array, timing: Dictionary, draft: Dictionary) -> String:
	var info_txt: String = ""
	if pts.size() > 0:
		if bool(draft.get("route", {}).get("unreachable", false)):
			return ""
		if type in ["foot", "mobile"]:
			var rt: float = float(draft.cycle_time)
			if rt > 0.0:
				info_txt = "Время рейда (застава → последняя точка): %s · цикл туда-обратно: %s." % [GameData.hours_text(rt), GameData.hours_text(rt * 2.0)]
		elif type == "boat":
			info_txt = "Время прохода по реке от первой точки до последней: %s." % GameData.hours_text(float(draft.cycle_time))
		elif type == "secret":
			info_txt = "Выход с заставы: %s · на позиции с %s." % [state.clock_str(float(timing.work_start)), state.clock_str(float(editor.start))]
		elif type == "kpp":
			info_txt = "Выход с заставы: %s · на посту с %s." % [state.clock_str(float(timing.work_start)), state.clock_str(float(editor.start))]
	else:
		if mobile:
			if type == "boat":
				info_txt = "Касайтесь реки, чтобы добавить точки маршрута (лодка идёт по руслу)."
			elif type == "foot":
				info_txt = "Касайтесь клеток на карте — точки маршрута ставятся в центр клетки."
			elif type == "mobile":
				info_txt = "Касайтесь клеток у дороги — точки маршрута ставятся в центр клетки."
			else:
				info_txt = "Коснитесь клетки на карте — наряд встанет в её центр."
		elif type == "boat":
			info_txt = "Кликайте левой кнопкой мыши по реке, чтобы добавить точки маршрута (лодка идёт по руслу)."
		elif type == "foot":
			info_txt = "Кликайте по клеткам карты: каждая точка маршрута ставится в центр клетки."
		elif type == "mobile":
			info_txt = "Кликайте по клеткам у дороги: каждая точка маршрута ставится в центр клетки (не дальше 1 км от тракта)."
		else:
			info_txt = "Кликните по клетке карты — наряд встанет в её центр."
	return info_txt


func _editor_team_text(type: String, team: Dictionary) -> String:
	var member_ids: Array = team.get("member_ids", [])
	if int(team.get("commander_id", -1)) < 0 or member_ids.is_empty():
		return "—"
	var names: Array = []
	for sid in member_ids:
		names.append(state.soldier_name(int(sid)))
	var txt: String = "Командир: %s. Бойцы: %s." % [state.soldier_name(int(team.commander_id)), ", ".join(names)]
	if bool(team.get("dog", false)):
		txt += " С нарядом — кинолог с собакой «Альма» (+к поиску следов и обнаружению)."
	if bool(team.get("driver", false)):
		txt += " Водитель — тревожная группа выезжает на машине."
	if type == "reserve" and not bool(team.get("driver", false)):
		txt += " Водителя нет — группа будет выдвигаться бегом."
	if bool(team.get("motorist", false)):
		txt += " Моторист за штурвалом лодки."
	return txt


## Полная сборка панели редактора (при открытии, смене типа наряда, закрытии справки).
func _build_editor() -> void:
	var sv: int = 0 if _reset_scroll else right_scroll.scroll_vertical
	_reset_scroll = false
	Ui.clear(right_header)
	Ui.clear(right_content)
	Ui.clear(right_footer)
	editor_ui = {}
	var type: String = editor.type
	var tinfo: Dictionary = GameData.PATROL_TYPES[type]

	# заголовок
	var title_txt: String = "ФОРМИРОВАНИЕ НАРЯДА"
	if int(editor.existing_id) >= 0:
		var ep: Dictionary = state.plan_by_id(int(editor.existing_id))
		if not ep.is_empty():
			title_txt = "РЕДАКТИРОВАНИЕ: " + str(ep.label).to_upper()
	right_header.add_child(Ui.label(title_txt, 18, Ui.C_GREEN, "bold"))
	var sub := Ui.label("1. Тип наряда · 2. Место или маршрут на карте · 3. Время и командир", 11.5, Ui.C_INK_SOFT, "italic", true)
	right_header.add_child(sub)
	right_header.add_child(Ui.hline(Ui.C_INK_SOFT))

	# 1. тип наряда
	right_content.add_child(Ui.label("ТИП НАРЯДА", 11.5, Ui.C_INK_SOFT, "mono"))
	var tg := GridContainer.new()
	tg.columns = 2
	tg.add_theme_constant_override("h_separation", 5)
	tg.add_theme_constant_override("v_separation", 5)
	for key in GameData.PATROL_ORDER:
		var tt: Dictionary = GameData.PATROL_TYPES[key]
		var tb := Ui.button(tt.name, "primary" if key == type else "ghost", 13, 34)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(_on_type_pressed.bind(key))
		tg.add_child(tb)
	right_content.add_child(tg)
	var desc := Ui.panel(Ui.C_PAPER_LIGHT, Ui.C_INK_SOFT, 1, 8)
	var dv := _vbox(3)
	desc.add_child(dv)
	dv.add_child(Ui.label(tinfo.desc, 12.5, Ui.C_INK, "body", true))
	if str(tinfo.req) != "":
		dv.add_child(Ui.label("Требования и особенности: " + str(tinfo.req), 12, Ui.C_GOLD_DARK.darkened(0.25), "bold", true))
	right_content.add_child(desc)

	# 2. размещение
	right_content.add_child(Ui.hline(Ui.C_INK_FAINT))
	var hint_txt: String = Ui.touch_text(str(tinfo.hint))
	if type == "reserve":
		right_content.add_child(Ui.label("РАЗМЕЩЕНИЕ НА КАРТЕ", 11.5, Ui.C_INK_SOFT, "mono"))
		right_content.add_child(Ui.label(hint_txt, 12.5, Ui.C_INK, "body", true))
	else:
		var ph := _hbox(6)
		ph.add_child(Ui.label("МЕСТО И МАРШРУТ НА КАРТЕ", 11.5, Ui.C_INK_SOFT, "mono"))
		ph.add_child(Ui.spacer(true))
		if type in ["foot", "boat", "mobile"]:
			var pc := Ui.label("", 11, Ui.C_INK_SOFT, "mono")
			ph.add_child(pc)
			editor_ui["points_count"] = pc
		right_content.add_child(ph)
		right_content.add_child(Ui.label(hint_txt, 12.5, Ui.C_INK, "body", true))
		var info_lbl := Ui.label("", 12.5, Ui.C_INK_SOFT, "body", true)
		right_content.add_child(info_lbl)
		editor_ui["info_label"] = info_lbl
		var pr := _hbox(6)
		var b_undo := Ui.button("Отменить точку", "ghost", 12, 30)
		b_undo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b_undo.pressed.connect(_on_editor_undo)
		pr.add_child(b_undo)
		var b_clear := Ui.button("Очистить", "ghost", 12, 30)
		b_clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b_clear.pressed.connect(_on_editor_clear)
		pr.add_child(b_clear)
		right_content.add_child(pr)
		editor_ui["undo_btn"] = b_undo
		editor_ui["clear_btn"] = b_clear
		var note_lbl := Ui.label("", 12.5, Ui.C_RED_DARK, "bold", true)
		note_lbl.visible = false
		right_content.add_child(note_lbl)
		editor_ui["note_label"] = note_lbl

	# 3. время
	if type != "reserve":
		right_content.add_child(Ui.hline(Ui.C_INK_FAINT))
		right_content.add_child(Ui.label("ВРЕМЯ", 11.5, Ui.C_INK_SOFT, "mono"))
		var row1 := _hbox(6)
		var l1 := Ui.label("На позиции с:" if type in ["secret", "kpp"] else "Выход:", 13, Ui.C_INK)
		l1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row1.add_child(l1)
		var bm := Ui.button("−30 мин", "ghost", 12, 30)
		bm.pressed.connect(_on_editor_start.bind(-30.0))
		row1.add_child(bm)
		var vl := Ui.label("", 16, Ui.C_INK, "mono")
		vl.custom_minimum_size.x = 58
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row1.add_child(vl)
		var bp := Ui.button("+30 мин", "ghost", 12, 30)
		bp.pressed.connect(_on_editor_start.bind(30.0))
		row1.add_child(bp)
		right_content.add_child(row1)
		editor_ui["start_value"] = vl
		var row2 := _hbox(6)
		var l2 := Ui.label("Продолжительность:", 13, Ui.C_INK)
		l2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row2.add_child(l2)
		var dm := Ui.button("−1 ч", "ghost", 12, 30)
		dm.pressed.connect(_on_editor_dur.bind(-60.0))
		row2.add_child(dm)
		var dl := Ui.label("", 15, Ui.C_INK, "mono")
		dl.custom_minimum_size.x = 86
		dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row2.add_child(dl)
		var dp := Ui.button("+1 ч", "ghost", 12, 30)
		dp.pressed.connect(_on_editor_dur.bind(60.0))
		row2.add_child(dp)
		right_content.add_child(row2)
		editor_ui["dur_value"] = dl
		var sched := Ui.label("", 12.5, Ui.C_INK_SOFT, "body", true)
		right_content.add_child(sched)
		editor_ui["schedule_label"] = sched

	# командир
	right_content.add_child(Ui.hline(Ui.C_INK_FAINT))
	var ch := _hbox(6)
	ch.add_child(Ui.label("КОМАНДИР НАРЯДА", 11.5, Ui.C_INK_SOFT, "mono"))
	ch.add_child(Ui.spacer(true))
	ch.add_child(Ui.label("сержант или офицер", 10.5, Ui.C_INK_FAINT, "italic"))
	right_content.add_child(ch)
	var no_cmd := Ui.label("На это время нет свободного командира. Измените время или тип наряда (тревожная группа занимает командира на все сутки).", 12.5, Ui.C_RED_DARK, "body", true)
	no_cmd.visible = false
	right_content.add_child(no_cmd)
	editor_ui["no_cmd_label"] = no_cmd
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.item_selected.connect(_on_editor_commander_selected)
	right_content.add_child(ob)
	editor_ui["commander_option"] = ob
	editor_ui["cmd_ids"] = []

	# состав
	right_content.add_child(Ui.label("СОСТАВ НАРЯДА", 11.5, Ui.C_INK_SOFT, "mono"))
	var team_lbl := Ui.label("—", 12.5, Ui.C_INK, "body", true)
	right_content.add_child(team_lbl)
	editor_ui["team_label"] = team_lbl

	# ошибки и предупреждения (блок обновляется на месте)
	var msgs := _vbox(4)
	right_content.add_child(msgs)
	editor_ui["msgs_box"] = msgs

	# кнопки
	right_footer.add_child(Ui.hline(Ui.C_INK_FAINT))
	var bh := _hbox(6)
	var bsave := Ui.button("СОХРАНИТЬ НАРЯД", "primary", 15, 44)
	bsave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bsave.pressed.connect(_on_editor_save)
	bh.add_child(bsave)
	var bcancel := Ui.button("ОТМЕНА", "ghost", 13, 44)
	bcancel.custom_minimum_size.x = 96
	bcancel.pressed.connect(_on_editor_cancel)
	bh.add_child(bcancel)
	right_footer.add_child(bh)
	editor_ui["save_btn"] = bsave
	# первичное заполнение значений (без пересборки)
	_update_editor_dynamic()
	_schedule_scroll_restore(sv)


## Обновляет изменяемые поля редактора «на месте»: время, командир, состав, ошибки.
## Панель не пересобирается, поэтому прокрутка не сбрасывается.
func _update_editor_dynamic() -> void:
	if current_view != "editor" or editor.is_empty() or editor_ui.is_empty():
		return
	var type: String = editor.type
	var pts: Array = editor.points
	var timing: Dictionary = state.compute_timing(type, pts, float(editor.start), float(editor.duration))
	var cmd_ids: Array = []
	if timing.errs.is_empty():
		for cs in state.free_commanders(float(timing.busy_start), float(timing.busy_end), int(editor.existing_id)):
			cmd_ids.append(int(cs.id))
	if not cmd_ids.has(int(editor.commander_id)):
		editor.commander_id = int(cmd_ids[0]) if cmd_ids.size() > 0 else -1
	editor_ui["cmd_ids"] = cmd_ids
	var draft: Dictionary = state.compute_plan_draft(type, pts, float(editor.start), float(editor.duration), int(editor.commander_id), int(editor.existing_id))

	# размещение
	if editor_ui.has("points_count"):
		(editor_ui.points_count as Label).text = "точек: %d / %d" % [pts.size(), GameState.ROUTE_POINT_MAX]
	if editor_ui.has("info_label"):
		(editor_ui.info_label as Label).text = _editor_info_text(type, pts, timing, draft)
	if editor_ui.has("undo_btn"):
		(editor_ui.undo_btn as Button).disabled = pts.is_empty()
		(editor_ui.clear_btn as Button).disabled = pts.is_empty()
	if editor_ui.has("note_label"):
		var nl: Label = editor_ui.note_label
		nl.text = str(editor.note)
		nl.visible = str(editor.note) != ""
	# время
	if editor_ui.has("start_value"):
		(editor_ui.start_value as Label).text = state.clock_str(float(editor.start))
		(editor_ui.dur_value as Label).text = GameData.hours_text(float(editor.duration))
		(editor_ui.schedule_label as Label).text = state.format_schedule(timing, type)
	# командир
	var ob: OptionButton = editor_ui.commander_option
	var no_cmd: Label = editor_ui.no_cmd_label
	if cmd_ids.is_empty():
		ob.visible = false
		no_cmd.visible = true
	else:
		no_cmd.visible = false
		ob.visible = true
		ob.clear()
		var sel_i: int = 0
		for i in range(cmd_ids.size()):
			var cs2: Dictionary = state.soldier(int(cmd_ids[i]))
			ob.add_item("%s %s · уст. %d%% · опыт %d" % [cs2.rank_short, cs2.surname, int(round(float(cs2.fatigue))), int(cs2.exp)], i)
			if int(cmd_ids[i]) == int(editor.commander_id):
				sel_i = i
		ob.select(sel_i)
	# состав
	(editor_ui.team_label as Label).text = _editor_team_text(type, draft.get("team", {}))
	# ошибки и предупреждения
	var msgs: VBoxContainer = editor_ui.msgs_box
	Ui.clear(msgs)
	var errs: Array = draft.get("errors", [])
	var warns: Array = draft.get("warnings", [])
	for w in warns:
		if not errs.has(w):
			msgs.add_child(Ui.label("△ " + str(w), 12.5, Ui.C_GOLD_DARK.darkened(0.3), "bold", true))
	for e in errs:
		msgs.add_child(Ui.label("• " + str(e), 12.5, Ui.C_RED_DARK, "bold", true))
	# кнопка сохранения
	(editor_ui.save_btn as Button).disabled = not errs.is_empty()
	# карта: предпросмотр маршрута/точки
	_refresh_editor_map_preview()
	map_view.queue_redraw()


# ====================================================================== ИСПОЛНЕНИЕ СУТОК

func _setup_execution_ui() -> void:
	_exec_sig_last = ""
	_exec_log_count = -1
	Ui.clear(right_header)
	Ui.clear(right_content)
	Ui.clear(right_footer)
	lbl_exec_sub = null
	exec_tutorial_box = null
	exec_alerts_box = null
	exec_plans_box = null
	exec_stats_label = null
	exec_log_scroll = null
	exec_log_rt = null

	var h := _hbox(8)
	h.add_child(Ui.label("ОБСТАНОВКА", 21, Ui.C_GREEN, "bold"))
	h.add_child(Ui.spacer(true))
	h.add_child(Ui.label("ДЕНЬ %d / %d" % [state.day, GameData.DAYS], 12, Ui.C_RED, "mono"))
	right_header.add_child(h)
	lbl_exec_sub = Ui.label("", 12, Ui.C_INK_SOFT, "body", true)
	right_header.add_child(lbl_exec_sub)
	right_header.add_child(Ui.hline(Ui.C_INK_SOFT))

	exec_tutorial_box = VBoxContainer.new()
	exec_tutorial_box.add_theme_constant_override("separation", 6)
	exec_tutorial_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_content.add_child(exec_tutorial_box)
	exec_alerts_box = VBoxContainer.new()
	exec_alerts_box.add_theme_constant_override("separation", 6)
	exec_alerts_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_content.add_child(exec_alerts_box)
	right_content.add_child(Ui.label("НАРЯДЫ", 11.5, Ui.C_INK_SOFT, "mono"))
	exec_plans_box = VBoxContainer.new()
	exec_plans_box.add_theme_constant_override("separation", 6)
	exec_plans_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_content.add_child(exec_plans_box)

	right_footer.add_child(Ui.hline(Ui.C_INK_FAINT))
	exec_stats_label = Ui.label("", 12.5, Ui.C_INK, "bold")
	right_footer.add_child(exec_stats_label)
	var lh := _hbox(6)
	lh.add_child(Ui.label("ЖУРНАЛ СОБЫТИЙ", 11, Ui.C_INK_SOFT, "mono"))
	lh.add_child(Ui.spacer(true))
	if not mobile:
		lh.add_child(Ui.label("Пробел — пауза · 1–5 — скорость", 10, Ui.C_INK_FAINT, "mono"))
	right_footer.add_child(lh)
	exec_log_scroll = ScrollContainer.new()
	exec_log_scroll.custom_minimum_size = Vector2(0, 132 if mobile else 176)
	exec_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	exec_log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	right_footer.add_child(exec_log_scroll)
	exec_log_rt = RichTextLabel.new()
	exec_log_rt.fit_content = true
	exec_log_rt.scroll_active = false
	exec_log_rt.bbcode_enabled = false
	exec_log_rt.selection_enabled = false
	exec_log_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	exec_log_rt.add_theme_font_size_override("normal_font_size", 12)
	exec_log_rt.add_theme_font_override("normal_font", Ui.font_body)
	exec_log_rt.add_theme_constant_override("line_separation", 2)
	exec_log_scroll.add_child(exec_log_rt)


func _make_exec_sig() -> String:
	var parts: Array = [str(selected_plan_id), str(state.mode), str(_move_armed), "T%d" % state.tutorial_step]
	for a in state.unhandled_alerts():
		parts.append("A%d:%s:%s" % [int(a.id), str(a.kind), str(a.handled)])
	for p in state.plans:
		if p.finished:
			continue
		parts.append("P%d:%s:%d:%d:%d" % [int(p.id), str(p.state), int(p.target_vid), int(p.manual_alert), state.plan_people_count(p)])
	return "|".join(parts)


func _refresh_execution() -> void:
	if exec_alerts_box == null or not is_instance_valid(exec_alerts_box):
		_setup_execution_ui()
	lbl_exec_sub.text = "Приказ: сектор №%d на контроле. Погода: %s." % [state.priority_sector, state.weather_info().name]
	var sig: String = _make_exec_sig()
	if sig != _exec_sig_last:
		_exec_sig_last = sig
		_rebuild_exec_alerts()
		_rebuild_exec_plans()
	if _exec_log_count != state.messages.size():
		_exec_log_count = state.messages.size()
		_rebuild_exec_log()
	var ds: Dictionary = state.day_stats
	exec_stats_label.text = "Задержано: %d · Упущено: %d · Ранено: %d · Погибло: %d" % [int(ds.detained), int(ds.escaped), int(ds.wounded), int(ds.killed)]


func _rebuild_exec_alerts() -> void:
	Ui.clear(exec_alerts_box)
	if exec_tutorial_box != null and is_instance_valid(exec_tutorial_box):
		Ui.clear(exec_tutorial_box)
		if state.tutorial_step >= 4 and state.tutorial_step <= GameData.TUTORIAL_TOTAL:
			exec_tutorial_box.add_child(_tutorial_panel())
	for a in state.unhandled_alerts():
		var is_escape: bool = a.kind == "escape"
		var bg: Color = Ui.C_WARN_SOFT if is_escape else Ui.C_RED_SOFT
		var bcol: Color = Ui.C_GOLD_DARK if is_escape else Ui.C_RED
		var card := Ui.panel(bg, bcol, 2, 9)
		var v := _vbox(4)
		card.add_child(v)
		var h := _hbox(6)
		h.add_child(Ui.label(str(a.clock), 12, bcol if is_escape else Ui.C_RED, "mono"))
		var t := Ui.label(str(a.title), 13, Ui.C_INK if is_escape else Ui.C_RED_DARK, "bold", true)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(t)
		v.add_child(h)
		v.add_child(Ui.label(str(a.text), 12.5, Ui.C_INK, "body", true))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		v.add_child(flow)
		_fill_responder_buttons(a, flow, false)
		exec_alerts_box.add_child(card)


func _plan_state_color(p: Dictionary) -> Color:
	match p.state:
		"pursuit", "manual", "search", "retreat", "return":
			return Ui.C_RED_DARK
		"post", "route", "route_to_post", "reserve_idle":
			return C_GREEN_DARKEN
		"scheduled":
			return Ui.C_INK_SOFT
	return Ui.C_INK_SOFT


func _rebuild_exec_plans() -> void:
	Ui.clear(exec_plans_box)
	var list: Array = []
	for p in state.plans:
		if not p.finished:
			list.append(p)
	list.sort_custom(func(a, b): return (0 if a.state != "scheduled" else 1) < (0 if b.state != "scheduled" else 1))
	if list.is_empty():
		exec_plans_box.add_child(Ui.label("Наряды на сутки не назначены.", 12.5, Ui.C_INK_SOFT, "italic", true))
		return
	for p in list:
		exec_plans_box.add_child(_exec_plan_card(p))


func _exec_plan_card(p: Dictionary) -> Control:
	var sel: bool = int(p.id) == selected_plan_id
	var card := Ui.panel(Ui.C_GOLD if sel else Ui.C_PAPER_LIGHT, Ui.C_INK if sel else Ui.C_INK_SOFT, 2 if sel else 1, 7)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.gui_input.connect(_on_exec_card_input.bind(int(p.id)))
	var v := _vbox(3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	var h := _hbox(7)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(h)
	h.add_child(_mini_token(p, 26))
	var vb := _vbox(0)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(vb)
	var nl := Ui.label(p.label, 13.5, Ui.C_INK, "bold")
	nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(nl)
	var stl := Ui.label(state.plan_status_text(p), 12, _plan_state_color(p), "bold")
	stl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(stl)
	var meta := Ui.label("%s · %s" % [state.plan_time_text(p), GameData.plural(state.plan_people_count(p), "чел.", "чел.", "чел.")], 10.5, Ui.C_INK_SOFT, "body", true)
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(meta)
	if sel and p.active and p.state in ["manual", "search", "pursuit", "return"]:
		var b := Ui.button("Вернуть к задаче", "ghost", 12, 28)
		b.pressed.connect(_on_return_task_pressed.bind(int(p.id)))
		v.add_child(b)
	if sel and p.active and p.state in ["route", "post", "reserve_idle", "manual", "search"]:
		if mobile:
			# на телефоне приказ на движение даётся в два касания: кнопка → точка на карте
			var ab := Ui.button("Отменить указание точки" if _move_armed else "Указать точку на карте", "green_soft" if _move_armed else "primary", 13, 34)
			ab.pressed.connect(_on_arm_move_pressed)
			v.add_child(ab)
			var tip2: String = "Коснитесь карты — наряд выдвинется в указанную точку." if _move_armed else "Нажмите кнопку, затем коснитесь карты, чтобы направить наряд."
			var tl := Ui.label(tip2, 11.5, Ui.C_INK_SOFT, "italic", true)
			v.add_child(tl)
		elif p.state != "pursuit":
			var tip := Ui.label("Кликните по карте, чтобы направить наряд в нужную точку.", 11, Ui.C_INK_SOFT, "italic", true)
			v.add_child(tip)
	return card


func _on_exec_card_input(event: InputEvent, pid: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_patrol(pid)


func select_patrol(pid: int) -> void:
	if selected_plan_id == pid:
		selected_plan_id = -1
	else:
		selected_plan_id = pid
	_move_armed = false
	request_refresh()


func _on_return_task_pressed(pid: int) -> void:
	state.return_to_task(pid)
	_exec_sig_last = ""
	_alert_ov_sig = ""
	request_refresh()


func _rebuild_exec_log() -> void:
	if exec_log_rt == null or not is_instance_valid(exec_log_rt):
		return
	exec_log_rt.clear()
	for m in state.messages:
		var col: Color = Ui.C_INK
		match str(m.kind):
			"good":
				col = Color(0.12, 0.36, 0.15, 1.0)
			"bad":
				col = Ui.C_RED_DARK
			"alarm":
				col = Ui.C_RED
			"muted":
				col = Ui.C_INK_SOFT
			"warn":
				col = Ui.C_GOLD_DARK.darkened(0.3)
		exec_log_rt.push_color(Ui.C_INK_FAINT)
		exec_log_rt.add_text("[%s] " % str(m.clock))
		exec_log_rt.pop()
		exec_log_rt.push_color(col)
		exec_log_rt.add_text(str(m.text))
		exec_log_rt.pop()
		exec_log_rt.add_text("\n")
	_scroll_log_to_bottom.call_deferred()


func _scroll_log_to_bottom() -> void:
	await get_tree().process_frame
	if exec_log_scroll != null and is_instance_valid(exec_log_scroll):
		exec_log_scroll.scroll_vertical = 1000000


# ====================================================================== ОБРАБОТКА КАРТЫ И КЛАВИАТУРЫ

func _on_map_clicked(tile: Vector2) -> void:
	if current_view == "editor" and state.mode == "planning":
		_editor_map_click(tile)
		return
	if current_view == "planning" and state.mode == "planning":
		if selected_plan_id >= 0:
			selected_plan_id = -1
			response_deselect()
		return
	if current_view == "execution" and state.mode == "execution" and selected_plan_id >= 0:
		if mobile and not _move_armed:
			return
		var p: Dictionary = state.plan_by_id(selected_plan_id)
		if p.is_empty() or not p.active or p.finished:
			return
		if state.order_move(selected_plan_id, tile, -1):
			var cell: Vector2 = MapData.snap_cell(tile)
			if p.type == "boat":
				state.log_msg("Наряд «%s» получил приказ выдвинуться к реке (район клетки %02d-%02d)." % [p.label, int(floor(cell.x)) + 1, int(floor(cell.y)) + 1], "info")
			else:
				state.log_msg("Наряд «%s» получил приказ выдвинуться в клетку %02d-%02d." % [p.label, int(floor(cell.x)) + 1, int(floor(cell.y)) + 1], "info")
			_move_armed = false
			_alert_ov_sig = ""
			_exec_sig_last = ""
			request_refresh()


func response_deselect() -> void:
	_move_armed = false
	request_refresh()


func _on_map_right_clicked() -> void:
	if current_view == "editor":
		if editor.points.size() > 0:
			_editor_undo_point()
		else:
			_close_editor()
		return
	if selected_plan_id >= 0:
		selected_plan_id = -1
		response_deselect()


func _on_plan_clicked(pid: int) -> void:
	if current_view == "editor" or overlay_kind != "":
		return
	if state.mode == "planning":
		_select_plan_toggle(pid)
	elif state.mode == "execution":
		select_patrol(pid)


func _notification(what: int) -> void:
	if state == null or not mobile:
		return
	# На реальном телефоне: сворачивание/потеря фокуса — автоматическая пауза,
	# кнопка «Назад» — закрыть справку/редактор, снять выделение или поставить паузу.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if OS.has_feature("mobile") and state.mode == "execution" and state.speed > 0:
			last_speed = state.speed
			state.speed = 0
			if overlay_kind == "":
				state.save_game("auto")
			request_refresh()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if overlay_kind in ["help", "glossary", "menu", "book"]:
			_on_help_close()
		elif overlay_kind == "":
			if current_view == "editor":
				_close_editor()
			elif selected_plan_id >= 0:
				selected_plan_id = -1
				response_deselect()
			elif state.mode == "execution":
				_toggle_pause()


func _logical_from_window(pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform().affine_inverse() * pos


func _window_scale() -> float:
	var sx: float = absf(get_viewport().get_final_transform().get_scale().x)
	return sx if sx > 0.001 else 1.0


func _find_scroll_recursive(node: Node) -> ScrollContainer:
	if node is ScrollContainer and (node as ScrollContainer).is_visible_in_tree():
		return node as ScrollContainer
	for c in node.get_children():
		var r: ScrollContainer = _find_scroll_recursive(c)
		if r != null:
			return r
	return null


func _scroll_under(lpos: Vector2) -> ScrollContainer:
	if overlay_kind != "" and overlay_layer != null and overlay_layer.visible:
		var ms: ScrollContainer = _find_scroll_recursive(overlay_center)
		if ms != null and ms.get_global_rect().has_point(lpos):
			return ms
		return null
	if right_scroll != null and right_scroll.is_visible_in_tree() and right_scroll.get_global_rect().has_point(lpos):
		return right_scroll
	if exec_log_scroll != null and is_instance_valid(exec_log_scroll) and exec_log_scroll.is_visible_in_tree() and exec_log_scroll.get_global_rect().has_point(lpos):
		return exec_log_scroll
	return null


func _input(event: InputEvent) -> void:
	if not mobile:
		return
	# В _input события приходят уже в логических координатах вьюпорта
	# (push_input сам переводит координаты окна в координаты вьюпорта).
	# Касание: запоминаем, над какой прокручиваемой областью оно началось.
	# Само касание не перехватываем — кнопки и карточки получают обычный «щелчок».
	if event is InputEventScreenTouch:
		if event.pressed:
			var lpos: Vector2 = event.position
			_drag_scroll = _scroll_under(lpos)
			# С кнопки прокрутку не начинаем: при скролле содержимое уезжает вместе с пальцем,
			# и кнопка под пальцем получила бы и нажатие, и отпускание (эмуляция мыши из касания).
			_drag_active = _drag_scroll != null and not _touch_on_button(_drag_scroll, lpos)
			_drag_start_win = event.position
			_drag_last_pos = event.position
			_drag_threshold_met = false
			_drag_touch = event.index
		elif event.index == _drag_touch:
			_drag_active = false
			_drag_scroll = null
			_drag_touch = -1
	elif event is InputEventScreenDrag and _drag_active and event.index == _drag_touch:
		if not _drag_threshold_met:
			if _drag_start_win.distance_to(event.position) < 8.0:
				return
			_drag_threshold_met = true
		if _drag_scroll != null and is_instance_valid(_drag_scroll) and _drag_scroll.visible:
			# сдвиг берём по разнице логических координат — без пересчёта масштаба окна
			var dy: float = event.position.y - _drag_last_pos.y
			_drag_last_pos = event.position
			if absf(dy) > 0.01:
				_drag_scroll.scroll_vertical -= int(round(dy))
			get_viewport().set_input_as_handled()


## Началось ли касание на кнопке внутри прокручиваемой области.
func _touch_on_button(scroll: ScrollContainer, lpos: Vector2) -> bool:
	if scroll == null or not is_instance_valid(scroll):
		return false
	return _has_button_at(scroll, lpos)


func _has_button_at(node: Node, lpos: Vector2) -> bool:
	if node is BaseButton:
		var c: Control = node as Control
		if c.is_visible_in_tree() and c.get_global_rect().has_point(lpos):
			return true
	for ch in node.get_children():
		if _has_button_at(ch, lpos):
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: int = event.keycode
	if key == KEY_ESCAPE:
		if overlay_kind in ["help", "glossary", "menu", "book"]:
			_on_help_close()
			get_viewport().set_input_as_handled()
		elif overlay_kind == "" and current_view == "editor":
			_close_editor()
			get_viewport().set_input_as_handled()
		elif overlay_kind == "" and selected_plan_id >= 0:
			selected_plan_id = -1
			request_refresh()
			get_viewport().set_input_as_handled()
		return
	if overlay_kind != "" or state.mode != "execution":
		return
	if key == KEY_SPACE:
		_toggle_pause()
		get_viewport().set_input_as_handled()
	elif key in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		var speeds := {KEY_1: 1, KEY_2: 2, KEY_3: 4, KEY_4: 8, KEY_5: 16}
		_on_speed_pressed(int(speeds[key]))
		get_viewport().set_input_as_handled()


# ====================================================================== ГЛАВНЫЙ ЦИКЛ

func _process(delta: float) -> void:
	if state == null:
		return
	if _uitest_active:
		_uitest_time += delta
		if _uitest_time > 1200.0:
			print("UITEST TIMEOUT")
			get_tree().quit()
			return
	if state.mode == "execution" and state.speed > 0 and overlay_kind == "":
		# ограничиваем шаг: после сворачивания приложения время не «прыгает» вперёд
		var total_min: float = minf(delta, 0.25) * float(state.speed) / GameData.SEC_PER_GAME_MIN
		var remaining: float = total_min
		var guard: int = 0
		while remaining > 0.0001 and state.mode == "execution" and guard < 400:
			guard += 1
			var step: float = minf(remaining, 0.5)
			state.advance(step)
			remaining -= step
			if state.pause_pending:
				break
		if state.mode == "debrief":
			state.pause_pending = false
			state.speed = 0
			_on_day_finished()
		else:
			# звук новой тревоги
			var ua: Array = state.unhandled_alerts()
			if not ua.is_empty():
				var top_id: int = int(ua[ua.size() - 1].id)
				if top_id != _alert_sound_id:
					_alert_sound_id = top_id
					Sfx.play("alert", -3.0)
			# автосохранение в ходе суток (каждые 2 игровых часа)
			if state.day_time - _last_autosave_t >= 120.0:
				_last_autosave_t = state.day_time
				state.save_game("auto")
			if state.pause_pending:
				state.pause_pending = false
				state.speed = 0
				_exec_sig_last = ""
				_alert_ov_sig = ""
				state.save_game("auto")
				_do_refresh()
			else:
				refresh_timer += delta
				if refresh_timer >= 0.2:
					refresh_timer = 0.0
					if not refresh_queued:
						_do_refresh()


func _on_day_finished() -> void:
	# сутки завершены — показываем разбор
	exec_alerts_box = null
	exec_plans_box = null
	exec_tutorial_box = null
	alert_overlay.visible = false
	state.pause_pending = false
	state.save_game("auto")
	Sfx.play("stamp", -4.0)
	_do_refresh()
	_show_debrief()


# ====================================================================== ОТЛАДОЧНЫЕ СКРИНШОТЫ

func _wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(path)


func _run_autoshot(dir: String) -> void:
	await _wait_frames(4)
	await _shot(dir + "/01_intro.png")
	_on_intro_start()
	await _wait_frames(4)
	await _shot(dir + "/02_planning_empty.png")
	# волна 4: блок «Застава и работы» (прокручиваем панель к нему)
	var wlbl: Label = _find_label(right_content, "ЗАСТАВА И РАБОТЫ")
	if wlbl != null:
		right_scroll.ensure_control_visible(wlbl)
		await _wait_frames(4)
		await _shot(dir + "/02f_works_block.png")
	_reset_scroll = true
	request_refresh()
	await _wait_frames(3)
	_on_help_pressed()
	await _wait_frames(5)
	await _shot(dir + "/02b_help.png")
	_show_glossary()
	await _wait_frames(5)
	await _shot(dir + "/02c_glossary.png")
	_on_help_close()
	await _wait_frames(4)
	_on_menu_pressed()
	await _wait_frames(5)
	await _shot(dir + "/02d_menu.png")
	_show_service_book()
	await _wait_frames(5)
	await _shot(dir + "/02e_service_book.png")
	_on_help_close()
	await _wait_frames(4)
	# редактор: пеший дозор
	_open_editor(-1)
	await _wait_frames(3)
	editor.points = [Vector2(11.5, 5.3), Vector2(14.5, 5.3), Vector2(14.5, 7.2), Vector2(11.0, 7.6)]
	request_refresh()
	await _wait_frames(4)
	await _shot(dir + "/03_editor_foot.png")
	_on_editor_save()
	await _wait_frames(4)
	# секрет через редактор
	_open_editor(-1)
	_editor_set_type("secret")
	await _wait_frames(3)
	editor.points = [Vector2(12.2, 6.2)]
	editor.start = 480.0
	editor.duration = 360.0
	request_refresh()
	await _wait_frames(4)
	await _shot(dir + "/03b_editor_secret.png")
	_on_editor_save()
	await _wait_frames(3)
	# резерв и лодка
	state.save_plan(-1, "reserve", [], 0.0, 0.0, -1)
	var bp: Array = [state.map.river_pos(6.0), state.map.river_pos(14.5)]
	state.save_plan(-1, "boat", bp, 900.0, 480.0, -1)
	# хозяйство: часть людей — на работы, состояние КСП/техники/рубежа для наглядности
	state.ksp_fresh = 44.0
	state.ksp_profile = 52.0
	state.uaz_cond = 64.0
	state.boat_cond = 78.0
	state.line_ready = 46.0
	state.add_morale_soldier(16, -36.0)   # брюзга «унывает» — видно в карточке
	state.assign_work("plow_ksp")
	state.assign_work("political")
	selected_plan_id = int(state.plans[0].id)
	_reset_scroll = true
	request_refresh()
	await _wait_frames(5)
	await _shot(dir + "/04_planning_filled.png")
	var wlbl2: Label = _find_label(right_content, "ЗАСТАВА И РАБОТЫ")
	if wlbl2 != null:
		right_scroll.ensure_control_visible(wlbl2)
		await _wait_frames(3)
		if mobile:
			right_scroll.scroll_vertical += 175
		await _wait_frames(4)
		await _shot(dir + "/04b_works_assigned.png")
		var clbl: Label = _find_label(right_content, "КОМАНДИРЫ · ")
		if clbl != null:
			right_scroll.ensure_control_visible(clbl)
			await _wait_frames(3)
			right_scroll.scroll_vertical += (360 if mobile else 300)
			await _wait_frames(4)
			await _shot(dir + "/04c_personnel.png")
	_reset_scroll = true
	request_refresh()
	await _wait_frames(3)
	# волна 5: утреннее донесение с выбором поверх планирования
	if GameData.WAVE5_ENABLED:
		state.pending_event = state._make_event("kolkhoz_help")
		_do_refresh()
		await _wait_frames(5)
		await _shot(dir + "/04d_event_morning.png")
		if overlay_kind == "event" and not state.pending_event.is_empty():
			var mev: Dictionary = state.pending_event
			_on_event_option(mev, mev.options[0])
		await _wait_frames(3)
	# начало суток
	_on_start_day_pressed()
	state.speed = 8
	await _wait_frames(40)
	await _shot(dir + "/05_execution.png")
	# ждём тревогу (по реальному времени, до 45 секунд)
	var frames: int = 0
	var wait_start: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - wait_start < 45000:
		frames += 1
		await get_tree().process_frame
		if state.mode != "execution":
			break
		if state.speed == 0 and not state.unhandled_alerts().is_empty():
			break
	if state.mode == "execution":
		await _wait_frames(3)
		await _shot(dir + "/06_alert.png")
		var ua: Array = state.unhandled_alerts()
		if not ua.is_empty():
			var a: Dictionary = ua[ua.size() - 1]
			selected_plan_id = -1
			var list: Array = _ordered_responders(a)
			if not list.is_empty():
				_on_alert_dispatch(int(a.id), int(list[0].id))
				state.speed = 16
				await _wait_frames(100)
				await _shot(dir + "/07_after_dispatch.png")
	# промотать до разбора
	if state.mode == "execution":
		state.speed = 16
	frames = 0
	while state.mode == "execution" and frames < 9000:
		frames += 1
		await get_tree().process_frame
		if state.mode == "execution" and state.speed == 0:
			for a2 in state.unhandled_alerts():
				a2.handled = true
			state.speed = 16
	await _wait_frames(6)
	await _shot(dir + "/08_debrief.png")
	# проматываем оставшиеся сутки без нарядов, чтобы снять финальный экран
	var reward_shot: bool = false
	var snow_shot: bool = false
	var storm_shot: bool = false
	var blizzard_shot: bool = false
	var midnight_shot: bool = false
	for i in range(11):
		_on_debrief_continue()
		await _wait_frames(2)
		if overlay_kind == "reward":
			if not reward_shot:
				reward_shot = true
				await _wait_frames(3)
				await _shot(dir + "/08b_reward.png")
			if not state.reward_options.is_empty():
				_on_reward_chosen(str(state.reward_options[0]))
			await _wait_frames(2)
		# утреннее донесение перед планированием: выбираем первый вариант
		if overlay_kind == "event" and not state.pending_event.is_empty():
			var aev: Dictionary = state.pending_event
			var aopts: Array = aev.get("options", [])
			if not aopts.is_empty():
				_on_event_option(aev, aopts[0])
			await _wait_frames(3)
		if state.mode == "end":
			break
		if state.day == 8 and not storm_shot:
			# гроза: ливень, молнии и тёмная засветка на карте
			storm_shot = true
			state.weather = "storm"
			_reset_scroll = true
			_do_refresh()
			await _wait_frames(160)
			await _shot(dir + "/10a_storm.png")
		if state.day >= 9 and not snow_shot:
			snow_shot = true
			if state.weather != "snow":
				state.weather = "snow"
			_reset_scroll = true
			_do_refresh()
			await _wait_frames(6)
			await _shot(dir + "/10_winter_snow.png")
			if not blizzard_shot:
				blizzard_shot = true
				state.weather = "blizzard"
				_do_refresh()
				await _wait_frames(6)
				await _shot(dir + "/10b_blizzard.png")
		_on_start_day_pressed()
		state.speed = 0
		# волна 5: дневное событие с выбором (снимаем на вторые сутки)
		if state.day == 2 and not midnight_shot:
			midnight_shot = true
			state.midday_plan = "light_on_river"
			state.choice_time = 300.0
			state.day_time = 300.0
			state._check_events()
			if state.choice_pending:
				_do_refresh()
				await _wait_frames(5)
				await _shot(dir + "/05b_event_midday.png")
				state.resolve_pending_choice_ai()
				state.pause_pending = false
				_hide_modal()
				_do_refresh()
				await _wait_frames(2)
		var g: int = 0
		while state.mode == "execution" and g < 3000:
			g += 1
			state.advance(1.0)
		state.pause_pending = false
		_on_day_finished()
		await _wait_frames(3)
	if state.mode == "debrief":
		_on_debrief_continue()
		await _wait_frames(4)
	await _wait_frames(4)
	await _shot(dir + "/09_end.png")
	print("AUTOSHOT DONE mode=", state.mode, " overlay=", overlay_kind, " alerts=", state.alerts.size())
	get_tree().quit()


# ====================================================================== АВТОМАТИЧЕСКИЙ UI-ТЕСТ (--uitest)

func _find_button(node: Node, prefix: String) -> Button:
	if node is Button and (node as Button).text.begins_with(prefix) and (node as Button).is_visible_in_tree():
		return node
	for c in node.get_children():
		var r: Button = _find_button(c, prefix)
		if r != null:
			return r
	return null


func _find_label(node: Node, prefix: String) -> Label:
	if node is Label and (node as Label).text.begins_with(prefix) and (node as Label).is_visible_in_tree():
		return node
	for c in node.get_children():
		var r: Label = _find_label(c, prefix)
		if r != null:
			return r
	return null


func _collect_buttons(node: Node, prefix: String, out: Array) -> void:
	if node is Button and (node as Button).text.begins_with(prefix) and (node as Button).is_visible_in_tree():
		out.append(node)
	for c in node.get_children():
		_collect_buttons(c, prefix, out)


func _to_window_pos(pos: Vector2) -> Vector2:
	# логические координаты интерфейса -> физические координаты окна (важно при масштабировании)
	return get_viewport().get_final_transform() * pos


func _click_pos(pos: Vector2) -> void:
	var wp: Vector2 = _to_window_pos(pos)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	get_viewport().push_input(mm)
	await get_tree().process_frame
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = wp
	e.global_position = wp
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(e)
	await get_tree().process_frame
	var e2 := InputEventMouseButton.new()
	e2.button_index = MOUSE_BUTTON_LEFT
	e2.pressed = false
	e2.position = wp
	e2.global_position = wp
	get_viewport().push_input(e2)
	await get_tree().process_frame
	await get_tree().process_frame


func _find_option(node: Node) -> OptionButton:
	if node is OptionButton and (node as OptionButton).is_visible_in_tree():
		return node
	for c in node.get_children():
		var r: OptionButton = _find_option(c)
		if r != null:
			return r
	return null


## Прокручивает панель к кнопке (если она в прокручиваемой области) и нажимает её.
func _click_panel(btn: Button) -> void:
	if btn == null:
		print("FAIL  _click_panel: button is null")
		return
	if right_scroll != null and right_scroll.is_ancestor_of(btn):
		right_scroll.ensure_control_visible(btn)
		await _wait_frames(3)
	await _click_ctrl(btn)


func _click_ctrl(c: Control) -> void:
	if c == null:
		print("FAIL  _click_ctrl: control is null")
		return
	var pos: Vector2 = c.get_global_rect().get_center()
	var wp: Vector2 = _to_window_pos(pos)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	get_viewport().push_input(mm)
	await get_tree().process_frame
	var hov: Control = get_viewport().gui_get_hovered_control()
	if hov != c and (hov == null or not c.is_ancestor_of(hov)):
		print("WARN hover mismatch target=", c.get_path(), " rect=", c.get_global_rect(), " hovered=", hov.get_path() if hov != null else "null")
	await _click_pos(pos)


func _click_map_tile(tile: Vector2) -> void:
	await _click_pos(map_view.get_global_rect().position + map_view.to_px(tile))


func _drag_pos(from: Vector2, to: Vector2, steps: int = 10) -> void:
	var start: Vector2 = _to_window_pos(from)
	var target: Vector2 = _to_window_pos(to)
	var t0 := InputEventScreenTouch.new()
	t0.index = 0
	t0.pressed = true
	t0.position = start
	get_viewport().push_input(t0)
	await get_tree().process_frame
	var prev: Vector2 = start
	for i in range(1, steps + 1):
		var p: Vector2 = start.lerp(target, float(i) / float(steps))
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.position = p
		d.relative = p - prev
		prev = p
		get_viewport().push_input(d)
		await get_tree().process_frame
	var t1 := InputEventScreenTouch.new()
	t1.index = 0
	t1.pressed = false
	t1.position = target
	get_viewport().push_input(t1)
	await get_tree().process_frame
	await get_tree().process_frame


func _check(cond: bool, name: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + name)


func _press_key(keycode: int) -> void:
	var k := InputEventKey.new()
	k.keycode = keycode
	k.physical_keycode = keycode
	k.pressed = true
	get_viewport().push_input(k)
	await get_tree().process_frame
	var k2 := InputEventKey.new()
	k2.keycode = keycode
	k2.physical_keycode = keycode
	k2.pressed = false
	get_viewport().push_input(k2)
	await get_tree().process_frame
	await get_tree().process_frame


func _run_uitest() -> void:
	_uitest_active = true
	await _wait_frames(4)
	# 1. титульный экран: выбор сложности и старт
	var b_easy: Button = _find_button(overlay_center, "Учебная")
	_check(b_easy != null, "intro has difficulty selector")
	if b_easy != null:
		await _click_ctrl(b_easy)
		await _wait_frames(3)
		_check(state.difficulty == "easy" and overlay_kind == "intro", "easy difficulty selected on intro")
		var b_normal: Button = _find_button(overlay_center, "Обычная")
		_check(b_normal != null, "normal difficulty button present")
		if b_normal != null:
			await _click_ctrl(b_normal)
			await _wait_frames(3)
		_check(state.difficulty == "normal" and overlay_kind == "intro", "normal difficulty restored")
	var b := _find_button(overlay_center, "ПРИНЯТЬ")
	_check(b != null, "intro button exists")
	await _click_ctrl(b)
	await _wait_frames(3)
	_check(state.mode == "planning" and overlay_kind == "", "campaign started, planning view")
	_check(state.difficulty == "normal", "campaign runs on normal difficulty")
	_check(not state.daily_task.is_empty() and str(state.daily_task.get("id", "")) == "catch_one", "day 1 has a daily task")
	_check(speed_box.visible == false, "speed box hidden in planning")
	_check(current_view == "planning", "current view planning")
	# 1а. обучение: первый шаг и задача дня видны в планировании
	_check(state.tutorial_step == 1, "tutorial starts at step 1")
	var bskip: Button = _find_button(right_content, "Пропустить") if mobile else _find_button(right_content, "ПРОПУСТИТЬ ОБУЧЕНИЕ")
	_check(bskip != null, "tutorial panel with skip button shown in planning")
	_check(_find_label(right_content, "ЗАДАЧА ДНЯ") != null, "daily task block shown in planning brief")
	var bstart_hdr: Button = _find_button(right_header, "НАЧАТЬ СУТКИ")
	_check(bstart_hdr != null and _find_button(right_footer, "НАЧАТЬ СУТКИ") == null, "start-day button is pinned in the panel header, not in the scrolling footer")
	_check(_find_label(right_content, "КОМАНДИРЫ · 5") != null and _find_label(right_content, "БОЙЦЫ · 17") != null, "personnel list is split into commanders and soldiers")
	_check(_find_label(right_content, "свободно: 22 из 22") != null, "personnel header shows free count out of total")
	# 1б. волна 4: блок «Застава и работы», показатели, черты и мораль в карточках
	_check(_find_label(right_content, "ЗАСТАВА И РАБОТЫ") != null, "outpost works block shown in planning")
	_check(_find_label(right_content, "КСП · вспахана") != null and _find_label(right_content, "УАЗ") != null and _find_label(right_content, "Моторная лодка") != null and _find_label(right_content, "Рубеж прикрытия") != null and _find_label(right_content, "Мораль личного состава") != null,
		"outpost state meters shown: KSP, UAZ, boat, covering line, morale")
	_check(_find_label(right_content, "профиль ") != null and _find_label(right_content, "запчасти: ") != null, "KSP profile and spare parts shown in meters")
	var assign_btns: Array = []
	_collect_buttons(right_content, "Назначить", assign_btns)
	_check(assign_btns.size() == 7, "seven work rows with assign buttons (%d)" % assign_btns.size())
	var trait_lbl: Label = _find_label(right_content, "◆ ")
	_check(trait_lbl != null, "soldier cards show character trait")
	var mor_lbl: Label = _find_label(right_content, "уст. ")
	_check(mor_lbl != null and mor_lbl.text.contains("настр. "), "soldier cards show fatigue and morale")
	if not assign_btns.is_empty():
		await _click_panel(assign_btns[0])
		await _wait_frames(3)
		_check(state.works_today.size() == 1 and str(state.works_today[0].kind) == "plow_ksp", "first work (plow KSP) assigned from UI")
		_check(_find_button(right_content, "Отменить") != null and _find_label(right_content, "Назначены: ") != null, "assigned work shows its crew and cancel button")
		_check(_find_label(right_content, "занят · Вспахать КСП") != null, "soldier card marks the work as busy")
		_check(_find_label(right_content, "свободно: 19 из 22") != null, "work crew reduces free soldiers count to 19 of 22")
		var work_cancel: Button = _find_button(right_content, "Отменить")
		if work_cancel != null:
			await _click_panel(work_cancel)
			await _wait_frames(3)
		_check(state.works_today.is_empty() and _find_label(right_content, "свободно: 22 из 22") != null, "cancelled work frees the crew")
	# 1в. волна 5: утреннее донесение с выбором (Esc не закрывает)
	if GameData.WAVE5_ENABLED:
		state.pending_event = state._make_event("kolkhoz_help")
		_do_refresh()
		await _wait_frames(3)
		_check(overlay_kind == "event", "morning event opens a modal over planning")
		_check(_find_label(overlay_center, "УТРЕННЕЕ ДОНЕСЕНИЕ") != null and _find_label(overlay_center, "ПРОСЬБА КОЛХОЗА") != null, "event modal shows kicker and title")
		var evb1: Button = _find_button(overlay_center, "Дать двух бойцов")
		var evb2: Button = _find_button(overlay_center, "Дать одного бойца")
		var evb3: Button = _find_button(overlay_center, "Отказать")
		_check(evb1 != null and evb2 != null and evb3 != null, "event modal shows all options as buttons")
		_check(evb1 != null and evb1.custom_minimum_size.y >= 44.0, "event option button is at least 44 px high")
		_check(evb3 != null and evb3.text == "Отказать" and _find_label(overlay_center, "−1 боец до 16:00 · +2 к оценке") != null and _find_label(overlay_center, "−2 к оценке") != null, "event hints are separate labels, not merged into button text")
		await _press_key(KEY_ESCAPE)
		await _wait_frames(3)
		_check(overlay_kind == "event", "Esc does not close the event modal")
		var rating_before_ev: float = state.rating
		if evb3 != null:
			await _click_ctrl(evb3)
			await _wait_frames(4)
		_check(overlay_kind == "" and state.pending_event.is_empty() and state.mode == "planning", "event choice closes the modal and returns to planning")
		_check(is_equal_approx(state.rating, rating_before_ev - 2.0) and state.chronicle.size() == 1, "event choice applied (rating −2, chronicle recorded)")
	# 2. справка и словарь
	var bh: Button = _find_button(self, "?") if mobile else _find_button(self, "СПРАВКА")
	_check(bh != null, "help button exists")
	await _click_ctrl(bh)
	await _wait_frames(3)
	_check(overlay_kind == "help", "help opened")
	var bgl: Button = _find_button(overlay_center, "СЛОВАРЬ")
	_check(bgl != null, "glossary button present in help")
	if bgl != null:
		await _click_ctrl(bgl)
		await _wait_frames(3)
		_check(overlay_kind == "glossary", "glossary opened from help")
		await _click_ctrl(_find_button(overlay_center, "ПОНЯТНО"))
		await _wait_frames(3)
		_check(overlay_kind == "", "glossary closed")
	else:
		await _click_ctrl(_find_button(overlay_center, "ПОНЯТНО"))
		await _wait_frames(3)
		_check(overlay_kind == "", "help closed")
	# 2а. меню: звук, сохранение в слот и загрузка
	var bm: Button = _find_button(self, "≡") if mobile else _find_button(self, "МЕНЮ")
	_check(bm != null, "menu button exists")
	if bm != null:
		await _click_ctrl(bm)
		await _wait_frames(3)
		_check(overlay_kind == "menu", "menu opened")
		# «Книга службы» открывается из меню и возвращается в меню
		var bbook: Button = _find_button(overlay_center, "КНИГА СЛУЖБЫ")
		_check(bbook != null, "service book button present in menu")
		if bbook != null:
			await _click_ctrl(bbook)
			await _wait_frames(3)
			_check(overlay_kind == "book", "service book opened from menu")
			await _click_ctrl(_find_button(overlay_center, "К МЕНЮ"))
			await _wait_frames(3)
			_check(overlay_kind == "menu", "service book returns to menu")
		var snd_before: bool = Sfx.enabled
		var bsnd: Button = _find_button(overlay_center, "ЗВУК:")
		_check(bsnd != null, "sound toggle present in menu")
		if bsnd != null:
			await _click_ctrl(bsnd)
			await _wait_frames(3)
			_check(Sfx.enabled != snd_before, "sound toggle flips sound state")
			var bsnd2: Button = _find_button(overlay_center, "ЗВУК:")
			if bsnd2 != null:
				await _click_ctrl(bsnd2)
				await _wait_frames(3)
			_check(Sfx.enabled == snd_before, "sound state restored")
		state.delete_save("slot3")
		_show_menu()
		await _wait_frames(3)
		var save_btns: Array = []
		_collect_buttons(overlay_center, "СОХРАНИТЬ", save_btns)
		_check(save_btns.size() == 4, "menu has 4 save slots (%d)" % save_btns.size())
		if save_btns.size() == 4:
			await _click_ctrl(save_btns[3])
			await _wait_frames(3)
			var s3: Dictionary = state.slot_info("slot3")
			_check(not s3.is_empty() and int(s3.day) == 1, "slot3 saved from menu")
			var load_btns: Array = []
			_collect_buttons(overlay_center, "ЗАГРУЗИТЬ", load_btns)
			_check(not load_btns.is_empty(), "load button appears for saved slot")
			if not load_btns.is_empty():
				await _click_ctrl(load_btns[load_btns.size() - 1])
				await _wait_frames(4)
				_check(overlay_kind == "" and state.mode == "planning" and state.day == 1, "slot3 loaded from menu, planning view")
				_check(state.plans.is_empty() and state.tutorial_step == 1, "loaded slot restores planning state")
		state.delete_save("slot3")
		if overlay_kind == "menu":
			await _click_ctrl(_find_button(overlay_center, "ПРОДОЛЖИТЬ"))
			await _wait_frames(3)
	# 2б. титульный экран: «Продолжить» загружает автосохранение
	_show_intro()
	await _wait_frames(3)
	var bauto: Button = _find_button(overlay_center, "ПРОДОЛЖИТЬ")
	_check(bauto != null, "intro shows continue button when autosave exists")
	if bauto != null:
		await _click_ctrl(bauto)
		await _wait_frames(4)
	_check(state.mode == "planning" and overlay_kind == "" and current_view == "planning", "continue from intro loads autosave into planning")
	# 3. создание пешего дозора
	await _click_panel(_find_button(right_content, "+ СФОРМИРОВАТЬ"))
	await _wait_frames(3)
	_check(current_view == "editor" and editor.type == "foot", "editor opened with foot")
	# 3а. мобильный дозор (УАЗ): тип наряда, привязка точек к дороге, отмена
	var bmob: Button = _find_button(right_content, "Мобильный дозор")
	_check(bmob != null, "mobile patrol type button present in editor")
	if bmob != null:
		await _click_ctrl(bmob)
		await _wait_frames(3)
		_check(editor.type == "mobile", "switched to mobile patrol")
		await _click_map_tile(Vector2(3.4, 15.4))
		await _wait_frames(2)
		_check(editor.points.is_empty() and str(editor.note).contains("дорог"), "mobile patrol rejected a cell far from the road")
		await _click_map_tile(Vector2(16.3, 6.3))
		await _click_map_tile(Vector2(17.5, 8.3))
		await _wait_frames(3)
		_check(editor.points.size() == 2 and (editor.points[0] as Vector2) == Vector2(16.5, 6.5) and (editor.points[1] as Vector2) == Vector2(17.5, 8.5), "mobile route points snapped to road cells")
		var mdraft: Dictionary = state.compute_plan_draft("mobile", editor.points, float(editor.start), float(editor.duration), int(editor.commander_id), int(editor.existing_id))
		_check(mdraft.errors.is_empty() and bool(mdraft.team.driver), "mobile draft valid and driven (errors=%s)" % str(mdraft.errors))
		var bmcancel: Button = _find_button(right_footer, "ОТМЕНА")
		_check(bmcancel != null, "cancel button present in mobile editor")
		if bmcancel != null:
			await _click_ctrl(bmcancel)
			await _wait_frames(3)
		_check(current_view == "planning" and state.plans.is_empty(), "mobile editor cancelled without saving")
		await _click_panel(_find_button(right_content, "+ СФОРМИРОВАТЬ"))
		await _wait_frames(3)
		_check(current_view == "editor" and editor.type == "foot", "foot editor reopened after mobile check")
	# клик по реке — должны получить отказ
	await _click_map_tile(Vector2(28.6, 12.0))
	_check(editor.points.is_empty() and str(editor.note) != "", "foot rejected river point")
	# клик по правому берегу за рекой (суша, но недостижим для пешего наряда) — тоже отказ
	await _click_map_tile(Vector2(30.4, 7.0))
	_check(editor.points.is_empty() and str(editor.note).contains("берег"), "foot rejected unreachable east-bank point")
	# точка на нашем берегу у реки принимается
	await _click_map_tile(Vector2(26.5, 5.6))
	await _wait_frames(3)
	_check(editor.points.size() == 1 and str(editor.note) == "", "foot accepted west-bank point near river")
	_check(editor.points.size() == 1 and (editor.points[0] as Vector2) == Vector2(26.5, 5.5), "clicked point snapped to cell center 27-06")
	var clr_btn: Button = _find_button(right_content, "Очистить")
	_check(clr_btn != null and not clr_btn.disabled, "clear route button enabled")
	if clr_btn != null:
		await _click_ctrl(clr_btn)
		await _wait_frames(3)
	_check(editor.points.is_empty(), "clear route button empties the route")
	await _click_map_tile(Vector2(11.5, 5.3))
	await _click_map_tile(Vector2(14.5, 5.3))
	await _click_map_tile(Vector2(14.5, 7.2))
	_check(editor.points.size() == 3, "foot route has 3 points via map clicks")
	_check(editor.points.size() == 3 and (editor.points[0] as Vector2) == Vector2(11.5, 5.5) and (editor.points[1] as Vector2) == Vector2(14.5, 5.5) and (editor.points[2] as Vector2) == Vector2(14.5, 7.5), "foot route points snapped to cell centers")
	# повторный клик по той же клетке не добавляет точку
	await _click_map_tile(Vector2(14.7, 7.3))
	await _wait_frames(2)
	_check(editor.points.size() == 3 and str(editor.note).contains("уже последняя"), "clicking the same cell again does not add a duplicate point")
	# правый клик — отмена последней точки (нажатие и отпускание)
	var rpos: Vector2 = _to_window_pos(map_view.get_global_rect().position + map_view.to_px(Vector2(14.5, 7.2)))
	var rc := InputEventMouseButton.new()
	rc.button_index = MOUSE_BUTTON_RIGHT
	rc.pressed = true
	rc.position = rpos
	rc.global_position = rpos
	rc.button_mask = MOUSE_BUTTON_MASK_RIGHT
	get_viewport().push_input(rc)
	await get_tree().process_frame
	var rc2 := InputEventMouseButton.new()
	rc2.button_index = MOUSE_BUTTON_RIGHT
	rc2.pressed = false
	rc2.position = rpos
	rc2.global_position = rpos
	get_viewport().push_input(rc2)
	await _wait_frames(3)
	_check(editor.points.size() == 2, "right click undid last waypoint")
	# выбор командира через выпадающий список
	var ob: OptionButton = _find_option(right_content)
	_check(ob != null and ob.item_count >= 2, "commander dropdown present")
	if ob != null and ob.item_count >= 2:
		var cmd_before: int = int(editor.commander_id)
		ob.select(1)
		ob.item_selected.emit(1)
		await _wait_frames(4)
		_check(int(editor.commander_id) != cmd_before and int(editor.commander_id) >= 0, "commander dropdown selection applied")
	var chosen_cmd: int = int(editor.commander_id)
	# прокрутка редактора не должна сбрасываться при изменении времени (проверяем на телефоне)
	if mobile:
		right_scroll.scroll_vertical = 0
		await _wait_frames(3)
		var sr_e: Rect2 = right_scroll.get_global_rect()
		# свайп, начатый на кнопке, не должен «нажимать» её и прокручивать панель
		var clr_safe: Button = _find_button(right_content, "Очистить")
		if clr_safe != null:
			var cpos: Vector2 = clr_safe.get_global_rect().get_center()
			if sr_e.has_point(cpos) and cpos.y - 160.0 > sr_e.position.y:
				await _drag_pos(cpos, cpos + Vector2(0.0, -160.0), 12)
				await _wait_frames(4)
				_check(editor.points.size() == 2 and right_scroll.scroll_vertical == 0, "mobile: swipe from a button does not click it or scroll (pts=%d, scroll=%d)" % [editor.points.size(), right_scroll.scroll_vertical])
		# свайп по свободному месту (текст/фон) прокручивает панель и не меняет маршрут
		var dfrom: Vector2 = Vector2(sr_e.position.x + sr_e.size.x * 0.5, sr_e.position.y + sr_e.size.y * 0.52)
		await _drag_pos(dfrom, dfrom + Vector2(0, -260), 14)
		await _wait_frames(5)
		var sv_before: int = right_scroll.scroll_vertical
		_check(sv_before > 20 and editor.points.size() == 2, "editor: panel scrolled by touch from free area, route intact (scroll=%d, pts=%d)" % [sv_before, editor.points.size()])
		var dur0: float = float(editor.duration)
		var plus_btn: Button = _find_button(right_content, "+1 ч")
		var minus_btn: Button = _find_button(right_content, "−1 ч")
		var s_plus: Button = _find_button(right_content, "+30 мин")
		var s_minus: Button = _find_button(right_content, "−30 мин")
		_check(plus_btn != null and minus_btn != null and s_plus != null and s_minus != null, "editor: time buttons present")
		if plus_btn != null:
			await _click_ctrl(plus_btn)
			await _wait_frames(4)
			_check(is_equal_approx(float(editor.duration), dur0 + 60.0), "editor: +1h button increases duration")
			_check(right_scroll.scroll_vertical == sv_before, "editor: scroll position kept after +1h (was %d, now %d)" % [sv_before, right_scroll.scroll_vertical])
		if minus_btn != null:
			await _click_ctrl(minus_btn)
			await _wait_frames(4)
			_check(is_equal_approx(float(editor.duration), dur0), "editor: -1h button decreases duration back")
			_check(right_scroll.scroll_vertical == sv_before, "editor: scroll position kept after -1h (was %d, now %d)" % [sv_before, right_scroll.scroll_vertical])
		var st0: float = float(editor.start)
		if s_plus != null:
			await _click_ctrl(s_plus)
			await _wait_frames(4)
			_check(is_equal_approx(float(editor.start), st0 + 30.0), "editor: +30 min button shifts start")
			_check(right_scroll.scroll_vertical == sv_before, "editor: scroll position kept after +30 min (was %d, now %d)" % [sv_before, right_scroll.scroll_vertical])
		if s_minus != null:
			await _click_ctrl(s_minus)
			await _wait_frames(4)
			_check(is_equal_approx(float(editor.start), st0), "editor: -30 min button shifts start back")
			_check(right_scroll.scroll_vertical == sv_before, "editor: scroll position kept after -30 min (was %d, now %d)" % [sv_before, right_scroll.scroll_vertical])
		# редактор продолжает работать после изменений: выбор командира из списка
		var ob2: OptionButton = _find_option(right_content)
		if ob2 != null and ob2.item_count >= 2:
			ob2.select(1)
			ob2.item_selected.emit(1)
			await _wait_frames(4)
			chosen_cmd = int(editor.commander_id)
			_check(right_scroll.scroll_vertical == sv_before, "editor: scroll position kept after commander change")
	# сохранить
	await _click_panel(_find_button(right_footer, "СОХРАНИТЬ НАРЯД"))
	await _wait_frames(4)
	_check(current_view == "planning" and state.plans.size() == 1, "foot patrol saved")
	_check(state.tutorial_step == 2, "tutorial advanced to step 2 after first patrol")
	if state.plans.size() == 1:
		_check(int(state.plans[0].commander_id) == chosen_cmd, "saved patrol led by chosen commander")
	if current_view != "planning":
		print("UITEST ABORT: foot patrol was not saved")
		get_tree().quit()
		return
	if state.plans.size() > 0:
		_check(state.plans[0].type == "foot" and state.plan_people_count(state.plans[0]) == 4, "foot patrol auto team of 4")
		_check(state.plans[0].points.size() == 2 and (state.plans[0].points[0] as Vector2) == Vector2(11.5, 5.5) and (state.plans[0].points[1] as Vector2) == Vector2(14.5, 5.5), "saved foot patrol keeps cell-centered route")
		_check(_find_label(right_content, "занят · ") != null, "busy soldier card shows the assigned patrol")
		_check(_find_label(right_content, "свободно: 18 из 22") != null, "personnel header shows free count after assigning a patrol")
	# 4. КПП: неверная точка, затем верная
	await _click_panel(_find_button(right_content, "+ СФОРМИРОВАТЬ"))
	await _wait_frames(2)
	await _click_panel(_find_button(right_content, "КПП на дороге"))
	await _wait_frames(3)
	_check(editor.type == "kpp", "switched to KPP")
	await _click_map_tile(Vector2(5.0, 9.0))
	_check(editor.points.is_empty() and str(editor.note) != "", "KPP rejected point away from road")
	await _click_map_tile(Vector2(15.55, 6.1))
	_check(editor.points.size() == 1, "KPP point accepted near road")
	_check(editor.points.size() == 1 and (editor.points[0] as Vector2) == Vector2(15.5, 6.5), "KPP point snapped to cell center 16-06")
	await _click_panel(_find_button(right_footer, "СОХРАНИТЬ НАРЯД"))
	await _wait_frames(3)
	_check(state.plans.size() == 2, "KPP saved")
	_check(state.tutorial_step == 3, "tutorial advanced to step 3 after second patrol")
	# 5. секрет
	await _click_panel(_find_button(right_content, "+ СФОРМИРОВАТЬ"))
	await _wait_frames(2)
	await _click_panel(_find_button(right_content, "Секрет"))
	await _wait_frames(3)
	_check(editor.type == "secret", "switched to secret")
	await _click_map_tile(Vector2(30.4, 7.3))
	await _wait_frames(2)
	_check(editor.points.is_empty() and str(editor.note).contains("берег"), "secret rejected east-bank point")
	await _click_map_tile(Vector2(26.3, 6.3))
	await _wait_frames(3)
	_check(editor.points.size() == 1 and str(editor.note) == "", "secret accepted west-bank point near river")
	_check(editor.points.size() == 1 and (editor.points[0] as Vector2) == Vector2(26.5, 6.5), "secret point snapped to cell center 27-07 (%s)" % str(editor.points[0] if editor.points.size() == 1 else "[]"))
	await _click_map_tile(Vector2(12.4, 5.7))
	await _wait_frames(2)
	_check(editor.points.size() == 1, "secret point accepted")
	_check(editor.points.size() == 1 and (editor.points[0] as Vector2) == Vector2(12.5, 5.5), "moved secret snapped to cell center 13-06")
	# командир выбирается в OptionButton; по умолчанию всё валидно?
	var save_btn := _find_button(right_footer, "СОХРАНИТЬ НАРЯД")
	_check(save_btn != null and not save_btn.disabled, "secret draft valid by default")
	await _click_ctrl(save_btn)
	await _wait_frames(3)
	_check(state.plans.size() == 3, "secret saved")
	# 6. лодочный дозор: клики по реке
	await _click_panel(_find_button(right_content, "+ СФОРМИРОВАТЬ"))
	await _wait_frames(2)
	await _click_panel(_find_button(right_content, "Лодочный дозор"))
	await _wait_frames(3)
	_check(editor.type == "boat", "switched to boat")
	await _click_map_tile(Vector2(6.0, 9.0))
	_check(editor.points.is_empty() and str(editor.note) != "", "boat rejected land point")
	await _click_map_tile(Vector2(28.5, 6.0))
	await _click_map_tile(Vector2(28.2, 11.0))
	await _wait_frames(2)
	_check(editor.points.size() == 2, "boat accepted two river points")
	save_btn = _find_button(right_footer, "СОХРАНИТЬ НАРЯД")
	_check(save_btn != null and not save_btn.disabled, "boat draft valid")
	if save_btn != null and not save_btn.disabled:
		await _click_ctrl(save_btn)
		await _wait_frames(3)
	_check(state.plans.size() == 4, "boat saved")
	# 7. тревожная группа
	await _click_panel(_find_button(right_content, "+ СФОРМИРОВАТЬ"))
	await _wait_frames(2)
	await _click_panel(_find_button(right_content, "Тревожная группа"))
	await _wait_frames(3)
	_check(editor.type == "reserve", "switched to reserve")
	save_btn = _find_button(right_footer, "СОХРАНИТЬ НАРЯД")
	await _click_ctrl(save_btn)
	await _wait_frames(3)
	_check(state.plans.size() == 5, "reserve saved")
	var has_driver := false
	for p in state.plans:
		if p.type == "reserve" and bool(p.driver):
			has_driver = true
	_check(has_driver, "reserve has driver")
	# 8. выбор наряда кликом по карте
	var foot_plan: Dictionary = state.plans[0]
	var tpos: Vector2 = map_view._token_pos.get(int(foot_plan.id), Vector2(-1, -1))
	_check(map_view._token_pos.has(int(foot_plan.id)), "foot token registered on map")
	if not map_view._token_pos.has(int(foot_plan.id)):
		# токен мог быть перекрыт другим нарядом — пропускаем шаг
		pass
	# 9. удаление последнего наряда кнопкой × (проверим на резерве)
	var reserve_plan: Dictionary = state.plans[state.plans.size() - 1]
	var rc_before: int = state.plans.size()
	# ищем кнопку "×" в карточке резерва сложно; удалим через прямую проверку хендлера
	_on_delete_plan_pressed(int(reserve_plan.id))
	await _wait_frames(3)
	_check(state.plans.size() == rc_before - 1, "delete plan handler works")
	# вернём резерв
	state.save_plan(-1, "reserve", [], 0.0, 0.0, -1)
	_reset_scroll = true
	_do_refresh()
	await _wait_frames(3)
	# 9а. прокрутка панели касанием (только мобильный режим)
	if mobile:
		var sv0: int = right_scroll.scroll_vertical
		var sr: Rect2 = right_scroll.get_global_rect()
		var drag_from: Vector2 = Vector2(sr.position.x + sr.size.x * 0.5, sr.position.y + sr.size.y * 0.28)
		await _drag_pos(drag_from, drag_from + Vector2(0, -170), 12)
		await _wait_frames(5)
		var sv1: int = right_scroll.scroll_vertical
		_check(sv1 > sv0, "mobile: touch drag scrolls the panel (%d -> %d)" % [sv0, sv1])
		right_scroll.scroll_vertical = 0
		await _wait_frames(3)
	# 9б. редактирование существующего наряда
	var edit_btn: Button = _find_button(right_content, "Ред.")
	_check(edit_btn != null, "edit button present on plan card")
	if edit_btn != null:
		var first_id: int = int(state.plans[0].id)
		await _click_ctrl(edit_btn)
		await _wait_frames(4)
		_check(current_view == "editor" and int(editor.get("existing_id", -2)) == first_id, "edit opens existing patrol in editor")
		var dur_before: float = float(editor.duration)
		var plus_btn: Button = _find_button(right_content, "+1 ч")
		_check(plus_btn != null and not plus_btn.disabled, "duration +1h button present")
		if plus_btn != null:
			await _click_ctrl(plus_btn)
			await _wait_frames(4)
		_check(is_equal_approx(float(editor.duration), dur_before + 60.0), "duration increased by 1 hour")
		await _click_panel(_find_button(right_footer, "СОХРАНИТЬ НАРЯД"))
		await _wait_frames(4)
		_check(current_view == "planning" and state.plans.size() == 5, "edited patrol saved without duplicating")
		var edited: Dictionary = state.plan_by_id(first_id)
		_check(not edited.is_empty() and is_equal_approx(float(edited.duration), dur_before + 60.0), "edited patrol keeps id and new duration")
	# 10. старт суток
	await _click_panel(_find_button(right_header, "НАЧАТЬ СУТКИ"))
	await _wait_frames(4)
	_check(state.mode == "execution" and current_view == "execution", "execution started")
	_check(state.tutorial_step == 4, "tutorial at step 4 in execution")
	var bskip2: Button = _find_button(exec_tutorial_box, "Пропустить") if mobile else _find_button(exec_tutorial_box, "ПРОПУСТИТЬ ОБУЧЕНИЕ")
	_check(bskip2 != null, "tutorial hint shown during execution")
	_check(state.speed > 0, "time is running after start")
	state.speed = 0
	_do_refresh()
	await _wait_frames(2)
	# 11. клавиши скорости
	await _press_key(KEY_4)
	_check(state.speed == 8, "key 4 sets speed x8")
	await _press_key(KEY_SPACE)
	_check(state.speed == 0, "space pauses")
	await _press_key(KEY_SPACE)
	_check(state.speed > 0, "space resumes")
	state.speed = 0
	# 11б. выбор наряда на карте и приказ кликом по карте
	state.advance(1.0)
	_exec_sig_last = ""
	_alert_ov_sig = ""
	_do_refresh()
	await _wait_frames(4)
	var rplan: Dictionary = {}
	for p in state.plans:
		if p.type == "reserve" and not p.finished:
			rplan = p
	_check(not rplan.is_empty() and map_view._token_pos.has(int(rplan.id)), "reserve token visible on execution map")
	if not rplan.is_empty():
		var tok_px: Vector2 = map_view.get_global_rect().position + (map_view._token_pos[int(rplan.id)] as Vector2)
		await _click_pos(tok_px)
		await _wait_frames(4)
		_check(selected_plan_id == int(rplan.id), "map click selects reserve patrol")
		if mobile:
			# на телефоне приказ даётся в два касания: сначала кнопка, затем карта
			await _click_map_tile(Vector2(10.8, 10.2))
			await _wait_frames(4)
			_check(str(rplan.state) != "manual", "mobile: tap on map without arming does not move patrol")
			var arm_btn: Button = _find_button(right_content, "Указать точку на карте")
			_check(arm_btn != null, "mobile: 'pick point on map' button present")
			if arm_btn != null:
				await _click_ctrl(arm_btn)
				await _wait_frames(4)
				_check(_move_armed, "mobile: move order armed after button press")
			await _click_map_tile(Vector2(10.8, 10.2))
		else:
			await _click_map_tile(Vector2(10.8, 10.2))
		await _wait_frames(4)
		_check(str(rplan.state) == "manual", "map click orders selected patrol to move (state=%s)" % str(rplan.state))
		_check((rplan.manual_target as Vector2) == Vector2(10.5, 10.5), "move order target snapped to cell center (%s)" % str(rplan.manual_target))
		var btask: Button = _find_button(right_content, "Вернуть к задаче")
		_check(btask != null, "return-to-task button appears for diverted patrol")
		if btask != null:
			await _click_ctrl(btask)
			await _wait_frames(4)
			_check(str(rplan.state) in ["return", "reserve_idle"], "return-to-task button works (state=%s)" % str(rplan.state))
		selected_plan_id = -1
		_do_refresh()
		await _wait_frames(3)
	# 12. прогон суток с кликами по тревогам
	var total_alerts := 0
	var events_seen := 0
	var days_done := 0
	var rewards_seen := 0
	var all_ok := true
	var book_before: int = ServiceBook.campaigns
	for day_idx in range(1, 13):
		var guard := 0
		while state.mode == "execution" and guard < 4000:
			guard += 1
			state.advance(1.0)
			if state.mode == "debrief":
				break
			if state.pause_pending:
				state.pause_pending = false
				_exec_sig_last = ""
				_alert_ov_sig = ""
				_do_refresh()
				await _wait_frames(2)
				# дневное событие с выбором (волна 5): обязательный выбор первого варианта
				if overlay_kind == "event":
					events_seen += 1
					var ev_btns: Array = []
					_collect_buttons(overlay_center, "", ev_btns)
					if not ev_btns.is_empty():
						await _click_ctrl(ev_btns[0])
						await _wait_frames(3)
					else:
						state.resolve_pending_choice_ai()
					state.speed = 0
					_do_refresh()
					await _wait_frames(2)
				var g2 := 0
				while alert_overlay.visible and overlay_kind == "" and g2 < 10:
					g2 += 1
					total_alerts += 1
					# на телефоне кнопки донесения — в карточке панели, на десктопе — в окне поверх карты
					var btn_root: Node = exec_alerts_box if mobile else alert_overlay
					var btn: Button = _find_button(btn_root, "НАПРАВИТЬ")
					if btn == null:
						btn = _find_button(btn_root, "РЕЗЕРВ")
					if btn == null:
						btn = _find_button(btn_root, "ИДТИ")
					if btn == null:
						btn = _find_button(btn_root, "АТАКОВАТЬ")
					if btn == null:
						btn = _find_button(btn_root, "ПРИНЯТО")
					if btn == null:
						btn = _find_button(btn_root, "ЗАКРЫТЬ")
					if btn == null:
						# закрываем напрямую, чтобы не зациклиться
						for a3 in state.unhandled_alerts():
							a3.handled = true
						_do_refresh()
						break
					await _click_ctrl(btn)
					await _wait_frames(2)
				if alert_overlay.visible and overlay_kind == "":
					for a4 in state.unhandled_alerts():
						a4.handled = true
					_do_refresh()
					await _wait_frames(2)
		if state.mode != "debrief":
			all_ok = false
			print("FAIL  day ", day_idx, " did not finish, mode=", state.mode, " time=", state.day_time)
			break
		state.pause_pending = false
		_on_day_finished()
		await _wait_frames(4)
		if overlay_kind != "debrief":
			all_ok = false
			print("FAIL  debrief overlay missing on day ", day_idx, " kind=", overlay_kind)
			break
		if day_idx == 1:
			_check(_find_label(overlay_center, "Задача дня:") != null, "daily task result shown in debrief")
		var cont := _find_button(overlay_center, "К ПЛАНИРОВАНИЮ")
		if cont == null:
			cont = _find_button(overlay_center, "ИТОГОВАЯ ОЦЕНКА")
		if day_idx == 12:
			await _click_ctrl(cont)
			await _wait_frames(4)
			_check(overlay_kind == "end" and state.mode == "end", "final end screen shown")
			_check(_find_label(overlay_center, "Сложность") != null, "end screen shows campaign difficulty")
			_check(state.medals_recorded and ServiceBook.campaigns == book_before + 1, "service book records the finished campaign (campaigns %d -> %d)" % [book_before, ServiceBook.campaigns])
		else:
			await _click_ctrl(cont)
			await _wait_frames(4)
			if overlay_kind == "reward":
				rewards_seen += 1
				var breward: Button = _find_button(overlay_center, "ВЫБРАТЬ")
				_check(breward != null, "reward choice button present after day %d" % day_idx)
				if breward != null:
					await _click_ctrl(breward)
					await _wait_frames(4)
			# утреннее донесение с выбором перед планированием следующего дня
			if overlay_kind == "event":
				events_seen += 1
				var m_btns: Array = []
				_collect_buttons(overlay_center, "", m_btns)
				if not m_btns.is_empty():
					await _click_ctrl(m_btns[0])
					await _wait_frames(4)
			if state.mode != "planning" or overlay_kind != "":
				all_ok = false
				print("FAIL  transition to next day planning, day=", day_idx, " mode=", state.mode, " overlay=", overlay_kind)
				break
			if day_idx == 1:
				_check(state.tutorial_step == -1, "tutorial finished after first day debrief")
			days_done += 1
			# на следующий день просто запускаем сутки без нарядов (проверка цикла)
			await _click_panel(_find_button(right_header, "НАЧАТЬ СУТКИ"))
			await _wait_frames(3)
			state.speed = 0
			if state.mode != "execution":
				all_ok = false
				print("FAIL  could not start day ", day_idx + 1)
				break
	_check(all_ok and days_done == 11, "full 12-day campaign loop through UI (days advanced: %d)" % days_done)
	_check(total_alerts > 0, "alert overlay was interacted with (%d alert views, %d choice events)" % [total_alerts, events_seen])
	_check(all_ok and rewards_seen == 2, "rewards offered after days 4 and 8 (%d)" % rewards_seen)
	_check(state.upgrades.size() == 2, "two upgrades chosen during campaign (%d)" % state.upgrades.size())
	_check(state.has_snow_cover(), "winter snow cover on day 12")
	# 13. новая кампания с финального экрана
	var bnew := _find_button(overlay_center, "НОВАЯ КАМПАНИЯ")
	_check(bnew != null, "new campaign button present")
	if bnew != null:
		await _click_ctrl(bnew)
		await _wait_frames(4)
		_check(state.mode == "planning" and state.day == 1 and overlay_kind == "", "new campaign restarts at day 1 planning")
		_check(state.tutorial_step == 1 and state.upgrades.is_empty() and state.soldiers.size() == 22, "new campaign resets tutorial, upgrades and roster")
		_check(state.earned_medals.is_empty() and not state.medals_recorded, "new campaign resets campaign medals state")
		var bskip3: Button = _find_button(right_content, "Пропустить") if mobile else _find_button(right_content, "ПРОПУСТИТЬ ОБУЧЕНИЕ")
		_check(bskip3 != null, "tutorial panel shown again in new campaign")
		if bskip3 != null:
			await _click_ctrl(bskip3)
			await _wait_frames(3)
			_check(state.tutorial_step == -1, "tutorial skip button hides the tutorial")
			_check(_find_button(right_content, "Пропустить") == null and _find_button(right_content, "ПРОПУСТИТЬ ОБУЧЕНИЕ") == null, "tutorial panel removed after skip")
	print("UITEST DONE")
	get_tree().quit()
