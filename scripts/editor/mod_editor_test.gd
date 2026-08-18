extends "res://scripts/editor/mod_editor.gd"

# 测试版编辑器只替换表现层。旧编辑器节点仍留在继承场景中并隐藏，
# 继续承担 project.json、资源解析、校验与 NovelInterface 预览逻辑。

const TEST_UI_FONT: FontFile = preload("res://assets/gui/font/方正兰亭准黑_GBK.ttf")

const COLOR_CANVAS := Color("0b0f14")
const COLOR_SURFACE := Color("10161d")
const COLOR_SURFACE_ALT := Color("151c24")
const COLOR_INPUT := Color("0e141a")
const COLOR_TEXT := Color("f1f3f5")
const COLOR_TEXT_MUTED := Color("8d97a2")
const COLOR_LINE := Color(0.72, 0.78, 0.84, 0.14)
const COLOR_LINE_STRONG := Color(0.72, 0.78, 0.84, 0.24)
const COLOR_CYAN := Color("48b8d3")
const COLOR_DANGER := Color("d45d65")

const LEFT_DOCK_WIDTH := 288.0
const RIGHT_DOCK_WIDTH := 280.0
const TIMELINE_HEIGHT := 252.0
const TIMELINE_STEP := 184.0
const TIMELINE_COMPACT_CELL_WIDTH := 92.0
const TIMELINE_START_X := 0.0
const TIMELINE_SURFACE_HEIGHT := 210.0
const TIMELINE_SCROLL_GUTTER := 10.0
const TIMELINE_ROW_HEIGHT := 42.0
const TIMELINE_ROW_Y := [0.0, 42.0, 84.0, 126.0, 168.0]
const TIMELINE_TRACK_LABEL_WIDTH := 72.0
const TIMELINE_TRIM_HIT_WIDTH := 10.0
const TIMELINE_TRIM_EDGE_SCROLL_ZONE := 28.0
const TIMELINE_TRIM_EDGE_SCROLL_SPEED := 680.0
const MAX_VISIBLE_RESOURCES := 36
const RESOURCE_SCROLL_GUTTER := 18.0
const RESOURCE_PAN_THRESHOLD := 7.0
const RESOURCE_PAN_VERTICAL_BIAS := 1.25
const RESOURCE_INERTIA_MAX_SPEED := 2200.0
const RESOURCE_INERTIA_FRICTION := 6.5
const RESOURCE_INERTIA_STOP_SPEED := 12.0
const RESOURCE_RELEASE_SAMPLE_TIMEOUT_USEC := 90000
const RESOURCE_VELOCITY_RESPONSE := 14.0
const BACKGROUND_PAGE_SIZE := 18
const BACKGROUND_THUMBNAIL_SIZE := Vector2i(160, 90)
const BACKGROUND_THUMBNAIL_MAX_ACTIVE_LOADS := 3
const BACKGROUND_THUMBNAIL_STARTS_PER_FRAME := 3
const BACKGROUND_THUMBNAIL_FINALIZE_PER_FRAME := 1
const BACKGROUND_THUMBNAIL_CACHE_SCHEMA := "v2"
const BACKGROUND_THUMBNAIL_CACHE_DIR := "user://cache/mod_editor/background_thumbnails/" + BACKGROUND_THUMBNAIL_CACHE_SCHEMA
const BACKGROUND_THUMBNAIL_ASSET_REVISION := "background-assets-2026-08-17"
const BACKGROUND_THUMBNAIL_DRAINER_GROUP := "background_thumbnail_threaded_drainer"
const BACKGROUND_THUMBNAIL_MEMORY_LIMIT := 256
const BACKGROUND_THUMBNAIL_PERSIST_QUEUE_LIMIT := 256
const BACKGROUND_THUMBNAIL_DISK_FILE_LIMIT := 2048
const BACKGROUND_THUMBNAIL_DISK_BYTE_LIMIT := 128 * 1024 * 1024
const RESOURCE_SEARCH_DEBOUNCE_SECONDS := 0.18

class TimelineSurface extends Control:
	var step_count: int = 0
	var cell_width: float = 184.0
	var compact_cell_width: float = 92.0
	var start_x: float = 0.0
	var surface_height: float = 210.0

	func configure(count: int, width: float) -> void:
		step_count = maxi(0, count)
		custom_minimum_size = Vector2(width, surface_height)
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("0d1319"), true)
		var row_lines := [0.0, 42.0, 84.0, 126.0, 168.0, surface_height - 1.0]
		for row_y in row_lines:
			draw_line(Vector2(0.0, row_y), Vector2(size.x, row_y), Color(0.72, 0.78, 0.84, 0.13), 1.0)
		var visible_steps := maxi(step_count + 1, int(ceil((size.x - start_x) / cell_width)))
		for i in range(visible_steps + 1):
			var x := start_x + float(i) * cell_width
			draw_line(Vector2(x, 0.0), Vector2(x, size.y), Color(0.72, 0.78, 0.84, 0.11), 1.0)
			# 对话占完整剧情步；其他轨道显示半步辅助线，维持原有紧凑宽度。
			var compact_x := x + compact_cell_width
			draw_line(Vector2(compact_x, 42.0), Vector2(compact_x, size.y), Color(0.72, 0.78, 0.84, 0.055), 1.0)

class TimelineOverlay extends Control:
	var playhead_index: int = -1
	var cell_width: float = 184.0
	var start_x: float = 0.0
	var drop_row: int = -1
	var drop_index: int = -1
	var drop_reveal := 0.0
	var row_bounds: Array[Vector2] = []
	var trim_row: int = -1
	var trim_start: int = -1
	var trim_end: int = -1

	func configure(width: float, height: float, bounds: Array[Vector2]) -> void:
		position = Vector2.ZERO
		size = Vector2(width, height)
		custom_minimum_size = size
		row_bounds = bounds.duplicate()
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		z_index = 100
		queue_redraw()

	func set_playhead(index: int) -> void:
		playhead_index = index
		queue_redraw()

	func set_drop_target(row: int, index: int) -> void:
		if drop_row == row and drop_index == index:
			return
		drop_row = row
		drop_index = index
		drop_reveal = 0.0
		set_process(drop_row >= 0)
		queue_redraw()

	func set_trim_preview(row: int, start: int, end: int) -> void:
		trim_row = row
		trim_start = start
		trim_end = end
		queue_redraw()

	func _process(delta: float) -> void:
		if drop_row < 0:
			set_process(false)
			return
		drop_reveal = move_toward(drop_reveal, 1.0, delta * 8.0)
		queue_redraw()
		if is_equal_approx(drop_reveal, 1.0):
			set_process(false)

	func _draw() -> void:
		if playhead_index >= 0:
			# 选中剧情步用列边界标识，避免穿过对话单元格的居中文字。
			var playhead_x := start_x + float(playhead_index) * cell_width
			draw_line(Vector2(playhead_x, 0.0), Vector2(playhead_x, size.y), Color("35c5df"), 2.0)
		if trim_row >= 0 and trim_row < row_bounds.size() and trim_end > trim_start:
			var trim_bounds: Vector2 = row_bounds[trim_row]
			var trim_x := start_x + float(trim_start) * cell_width
			var trim_width := float(trim_end - trim_start) * cell_width
			draw_rect(
				Rect2(trim_x, trim_bounds.x, trim_width, trim_bounds.y - trim_bounds.x),
				Color(0.28, 0.72, 0.83, 0.10),
				true
			)
			draw_line(Vector2(trim_x, trim_bounds.x), Vector2(trim_x, trim_bounds.y), Color("48b8d3"), 2.0)
			draw_line(Vector2(trim_x + trim_width, trim_bounds.x), Vector2(trim_x + trim_width, trim_bounds.y), Color("48b8d3"), 2.0)
		if drop_row < 0 or drop_index < 0 or drop_row >= row_bounds.size():
			return
		var bounds: Vector2 = row_bounds[drop_row]
		draw_rect(Rect2(0.0, bounds.x, size.x, bounds.y - bounds.x), Color(0.28, 0.72, 0.83, 0.10 * drop_reveal), true)
		var insert_x := start_x + float(drop_index) * cell_width
		var row_center := (bounds.x + bounds.y) * 0.5
		var half_height := (bounds.y - bounds.x - 4.0) * 0.5 * drop_reveal
		draw_line(Vector2(insert_x, row_center - half_height), Vector2(insert_x, row_center + half_height), Color("48b8d3"), 3.0)

class OverlayScrollIndicator extends Control:
	const EDGE_PADDING := 7.0
	const IDLE_THICKNESS := 2.0
	const ACTIVE_THICKNESS := 4.0
	const MIN_INDICATOR_WIDTH := 54.0
	const HIT_PADDING := 6.0
	const ACTIVITY_HOLD := 0.80

	var scroll_bar: HScrollBar
	var _hovered := false
	var _dragging := false
	var _drag_offset := 0.0
	var _activity_left := 0.0
	var _visual_alpha := 0.0
	var _visual_thickness := IDLE_THICKNESS
	var _visual_ratio := 0.0
	var _last_scroll_value := 0.0

	func setup(target_scroll_bar: HScrollBar) -> void:
		scroll_bar = target_scroll_bar
		_visual_ratio = _scroll_ratio()
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_HSIZE
		set_process(true)
		queue_redraw()

	func _has_point(point: Vector2) -> bool:
		if not _is_scrollable():
			return false
		return point.y >= size.y - 10.0 and point.y <= size.y

	func _process(delta: float) -> void:
		if scroll_bar == null or not is_instance_valid(scroll_bar):
			visible = false
			return
		visible = _is_scrollable()
		if not visible:
			return
		if _dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_dragging = false
		if not is_equal_approx(scroll_bar.value, _last_scroll_value):
			_last_scroll_value = scroll_bar.value
			_activity_left = ACTIVITY_HOLD
		_activity_left = maxf(0.0, _activity_left - delta)
		var target_alpha := 0.95 if _dragging else (0.72 if _hovered else (0.48 if _activity_left > 0.0 else 0.28))
		var target_thickness := ACTIVE_THICKNESS if _hovered or _dragging else IDLE_THICKNESS
		var response := 1.0 - exp(-18.0 * delta)
		var target_ratio := _scroll_ratio()
		_visual_ratio = target_ratio if _dragging else lerpf(_visual_ratio, target_ratio, response)
		_visual_alpha = lerpf(_visual_alpha, target_alpha, response)
		_visual_thickness = lerpf(_visual_thickness, target_thickness, response)
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			_hovered = true
			_activity_left = ACTIVITY_HOLD
		elif what == NOTIFICATION_MOUSE_EXIT:
			_hovered = false

	func _gui_input(event: InputEvent) -> void:
		if not _is_scrollable():
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var thumb := _thumb_rect()
				_dragging = true
				var thumb_hit := Rect2(thumb.position.x - HIT_PADDING, 0.0, thumb.size.x + HIT_PADDING * 2.0, size.y)
				_drag_offset = clampf(event.position.x - thumb.position.x, 0.0, thumb.size.x) if thumb_hit.has_point(event.position) else thumb.size.x * 0.5
				_set_scroll_from_pointer(event.position.x)
			else:
				_dragging = false
			_activity_left = ACTIVITY_HOLD
			accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_set_scroll_from_pointer(event.position.x)
			_activity_left = ACTIVITY_HOLD
			accept_event()

	func _draw() -> void:
		if not _is_scrollable() or _visual_alpha <= 0.01:
			return
		var thumb := _thumb_rect()
		var center_y := size.y - 4.0
		if _hovered or _dragging:
			draw_line(Vector2(EDGE_PADDING, center_y), Vector2(size.x - EDGE_PADDING, center_y), Color(0.28, 0.72, 0.83, 0.12 * _visual_alpha), 1.0, true)
		thumb.position.y = center_y - _visual_thickness * 0.5
		thumb.size.y = _visual_thickness
		_draw_pill(thumb, Color(0.28, 0.72, 0.83, _visual_alpha))

	func _is_scrollable() -> bool:
		return scroll_bar != null and is_instance_valid(scroll_bar) and scroll_bar.max_value > scroll_bar.page + 0.5

	func _thumb_rect() -> Rect2:
		var track_width := maxf(0.0, size.x - EDGE_PADDING * 2.0)
		if not _is_scrollable() or track_width <= 0.0:
			return Rect2(EDGE_PADDING, size.y - 5.0, track_width, IDLE_THICKNESS)
		var page_ratio := clampf(scroll_bar.page / maxf(scroll_bar.max_value, 1.0), 0.0, 1.0)
		var thumb_width := clampf(track_width * page_ratio, MIN_INDICATOR_WIDTH, track_width)
		var available_width := maxf(0.0, track_width - thumb_width)
		return Rect2(EDGE_PADDING + available_width * _visual_ratio, size.y - 5.0, thumb_width, IDLE_THICKNESS)

	func _set_scroll_from_pointer(pointer_x: float) -> void:
		var thumb := _thumb_rect()
		var track_width := maxf(0.0, size.x - EDGE_PADDING * 2.0)
		var available_width := maxf(0.0, track_width - thumb.size.x)
		if available_width <= 0.0:
			return
		var thumb_x := clampf(pointer_x - _drag_offset - EDGE_PADDING, 0.0, available_width)
		var max_scroll := maxf(0.0, scroll_bar.max_value - scroll_bar.page)
		scroll_bar.value = thumb_x / available_width * max_scroll
		_visual_ratio = _scroll_ratio()

	func _scroll_ratio() -> float:
		if not _is_scrollable():
			return 0.0
		var max_scroll := maxf(0.0, scroll_bar.max_value - scroll_bar.page)
		return 0.0 if max_scroll <= 0.0 else clampf(scroll_bar.value / max_scroll, 0.0, 1.0)

	func _draw_pill(rect: Rect2, color: Color) -> void:
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			return
		var radius := minf(rect.size.y * 0.5, rect.size.x * 0.5)
		var center_y := rect.position.y + rect.size.y * 0.5
		if rect.size.x > radius * 2.0:
			draw_rect(Rect2(rect.position.x + radius, rect.position.y, rect.size.x - radius * 2.0, rect.size.y), color, true)
		draw_circle(Vector2(rect.position.x + radius, center_y), radius, color)
		draw_circle(Vector2(rect.end.x - radius, center_y), radius, color)

class OverlayVerticalScrollIndicator extends Control:
	const EDGE_PADDING := 6.0
	const IDLE_THICKNESS := 2.0
	const ACTIVE_THICKNESS := 4.0
	const INDICATOR_LENGTH := 44.0
	const HIT_PADDING := 5.0
	const ACTIVITY_HOLD := 0.80

	var scroll_bar: VScrollBar
	var _hovered := false
	var _dragging := false
	var _drag_offset := 0.0
	var _activity_left := 0.0
	var _visual_alpha := 0.28
	var _visual_thickness := IDLE_THICKNESS
	var _last_scroll_value := 0.0

	func setup(target_scroll_bar: VScrollBar) -> void:
		scroll_bar = target_scroll_bar
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_VSIZE
		set_process(true)
		queue_redraw()

	func _has_point(point: Vector2) -> bool:
		if not _is_scrollable():
			return false
		var thumb := _thumb_rect()
		var hit_rect := Rect2(
			0.0,
			thumb.position.y - HIT_PADDING,
			size.x,
			thumb.size.y + HIT_PADDING * 2.0
		)
		return hit_rect.has_point(point)

	func _process(delta: float) -> void:
		if scroll_bar == null or not is_instance_valid(scroll_bar):
			visible = false
			return
		visible = _is_scrollable()
		if not visible:
			return
		if _dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_dragging = false
		if not is_equal_approx(scroll_bar.value, _last_scroll_value):
			_last_scroll_value = scroll_bar.value
			_activity_left = ACTIVITY_HOLD
		_activity_left = maxf(0.0, _activity_left - delta)
		var target_alpha := 0.95 if _dragging else (0.72 if _hovered else (0.48 if _activity_left > 0.0 else 0.28))
		var target_thickness := ACTIVE_THICKNESS if _hovered or _dragging else IDLE_THICKNESS
		var response := 1.0 - exp(-18.0 * delta)
		_visual_alpha = lerpf(_visual_alpha, target_alpha, response)
		_visual_thickness = lerpf(_visual_thickness, target_thickness, response)
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_ENTER:
			_hovered = true
			_activity_left = ACTIVITY_HOLD
		elif what == NOTIFICATION_MOUSE_EXIT:
			_hovered = false

	func _gui_input(event: InputEvent) -> void:
		if not _is_scrollable():
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var thumb := _thumb_rect()
				_dragging = true
				_drag_offset = clampf(event.position.y - thumb.position.y, 0.0, thumb.size.y)
				_set_scroll_from_pointer(event.position.y)
			else:
				_dragging = false
			_activity_left = ACTIVITY_HOLD
			accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_set_scroll_from_pointer(event.position.y)
			_activity_left = ACTIVITY_HOLD
			accept_event()

	func _draw() -> void:
		if not _is_scrollable() or _visual_alpha <= 0.01:
			return
		var thumb := _thumb_rect()
		var center_x := size.x * 0.5
		thumb.position.x = center_x - _visual_thickness * 0.5
		thumb.size.x = _visual_thickness
		_draw_vertical_pill(thumb, Color(0.28, 0.72, 0.83, _visual_alpha))

	func _is_scrollable() -> bool:
		return scroll_bar != null and is_instance_valid(scroll_bar) and scroll_bar.max_value > scroll_bar.page + 0.5

	func _thumb_rect() -> Rect2:
		var track_height := maxf(0.0, size.y - EDGE_PADDING * 2.0)
		if not _is_scrollable() or track_height <= 0.0:
			return Rect2(size.x * 0.5 - IDLE_THICKNESS * 0.5, EDGE_PADDING, IDLE_THICKNESS, track_height)
		var thumb_height := minf(INDICATOR_LENGTH, track_height)
		var available_height := maxf(0.0, track_height - thumb_height)
		var max_scroll := maxf(0.0, scroll_bar.max_value - scroll_bar.page)
		var ratio := 0.0 if max_scroll <= 0.0 else clampf(scroll_bar.value / max_scroll, 0.0, 1.0)
		return Rect2(size.x * 0.5 - IDLE_THICKNESS * 0.5, EDGE_PADDING + available_height * ratio, IDLE_THICKNESS, thumb_height)

	func _set_scroll_from_pointer(pointer_y: float) -> void:
		var thumb := _thumb_rect()
		var track_height := maxf(0.0, size.y - EDGE_PADDING * 2.0)
		var available_height := maxf(0.0, track_height - thumb.size.y)
		if available_height <= 0.0:
			return
		var thumb_y := clampf(pointer_y - _drag_offset - EDGE_PADDING, 0.0, available_height)
		var max_scroll := maxf(0.0, scroll_bar.max_value - scroll_bar.page)
		scroll_bar.value = thumb_y / available_height * max_scroll

	func _draw_vertical_pill(rect: Rect2, color: Color) -> void:
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			return
		var radius := minf(rect.size.x * 0.5, rect.size.y * 0.5)
		var center_x := rect.position.x + rect.size.x * 0.5
		if rect.size.y > radius * 2.0:
			draw_rect(Rect2(rect.position.x, rect.position.y + radius, rect.size.x, rect.size.y - radius * 2.0), color, true)
		draw_circle(Vector2(center_x, rect.position.y + radius), radius, color)
		draw_circle(Vector2(center_x, rect.end.y - radius), radius, color)

class MusicPreviewGlyph extends Control:
	const STATE_PLAY := 0
	const STATE_PAUSE := 1
	const STATE_RESUME := 2
	const MUTED_COLOR := Color("8d97a2")
	const ACTIVE_COLOR := Color("48b8d3")

	var visual_state := STATE_PLAY

	func set_visual_state(next_state: int) -> void:
		if visual_state == next_state:
			return
		visual_state = next_state
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var color := ACTIVE_COLOR if visual_state != STATE_PLAY else MUTED_COLOR
		if visual_state == STATE_PAUSE:
			_draw_rounded_line(center + Vector2(-3.5, -6.0), center + Vector2(-3.5, 6.0), color)
			_draw_rounded_line(center + Vector2(3.5, -6.0), center + Vector2(3.5, 6.0), color)
		else:
			var points := PackedVector2Array([
				center + Vector2(-4.0, -7.0),
				center + Vector2(7.0, 0.0),
				center + Vector2(-4.0, 7.0),
			])
			draw_colored_polygon(points, color)

	func _draw_rounded_line(from: Vector2, to: Vector2, color: Color) -> void:
		const WIDTH := 2.6
		draw_line(from, to, color, WIDTH, true)
		draw_circle(from, WIDTH * 0.5, color)
		draw_circle(to, WIDTH * 0.5, color)

class FolderTileGlyph extends Control:
	var previews: Array = []
	var is_back := false

	func configure(texture_previews: Array, back_tile: bool = false) -> void:
		previews = texture_previews.duplicate()
		previews.resize(4)
		is_back = back_tile
		queue_redraw()

	func set_preview(index: int, texture: Texture2D) -> void:
		if index < 0 or index >= 4:
			return
		if previews.size() < 4:
			previews.resize(4)
		previews[index] = texture
		queue_redraw()

	func _draw() -> void:
		var folder_color := Color("315361")
		var folder_edge := Color("48b8d3")
		draw_rect(Rect2(8, 8, 25, 9), folder_color, true)
		draw_rect(Rect2(5, 14, size.x - 10, size.y - 20), folder_color, true)
		draw_rect(Rect2(6, 15, size.x - 12, size.y - 22), folder_edge, false, 1.0)
		if is_back:
			var center := Vector2(size.x * 0.5, size.y * 0.54)
			draw_line(center + Vector2(8, 0), center + Vector2(-7, 0), Color("d8eef3"), 2.2, true)
			draw_line(center + Vector2(-7, 0), center + Vector2(-1, -6), Color("d8eef3"), 2.2, true)
			draw_line(center + Vector2(-7, 0), center + Vector2(-1, 6), Color("d8eef3"), 2.2, true)
			return
		var preview_area := Rect2(9, 20, size.x - 18, size.y - 31)
		var gap := 2.0
		var cell_size := Vector2((preview_area.size.x - gap) * 0.5, (preview_area.size.y - gap) * 0.5)
		for index in range(mini(previews.size(), 4)):
			var texture := previews[index] as Texture2D
			if texture == null:
				continue
			var column := index % 2
			var row := int(float(index) / 2.0)
			var rect := Rect2(preview_area.position + Vector2(float(column) * (cell_size.x + gap), float(row) * (cell_size.y + gap)), cell_size)
			_draw_preview_covered(texture, rect)

	func _draw_preview_covered(texture: Texture2D, target_rect: Rect2) -> void:
		var texture_size := texture.get_size()
		if texture_size.x <= 0.0 or texture_size.y <= 0.0 or target_rect.size.x <= 0.0 or target_rect.size.y <= 0.0:
			return
		var target_aspect := target_rect.size.x / target_rect.size.y
		var source_aspect := texture_size.x / texture_size.y
		var source_rect := Rect2(Vector2.ZERO, texture_size)
		if source_aspect > target_aspect:
			var cropped_width := texture_size.y * target_aspect
			source_rect.position.x = (texture_size.x - cropped_width) * 0.5
			source_rect.size.x = cropped_width
		else:
			var cropped_height := texture_size.x / target_aspect
			source_rect.position.y = (texture_size.y - cropped_height) * 0.5
			source_rect.size.y = cropped_height
		draw_texture_rect_region(texture, target_rect, source_rect)

class BackgroundThreadedLoadDrainer extends Node:
	var pending_paths: Array[String] = []

	func configure(paths: Array[String]) -> void:
		pending_paths = paths.duplicate()
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_process(not pending_paths.is_empty())

	func _process(_delta: float) -> void:
		for index in range(pending_paths.size() - 1, -1, -1):
			var path := pending_paths[index]
			var status := ResourceLoader.load_threaded_get_status(path)
			if status in [ResourceLoader.THREAD_LOAD_LOADED, ResourceLoader.THREAD_LOAD_FAILED]:
				var _released_resource: Resource = ResourceLoader.load_threaded_get(path)
				pending_paths.remove_at(index)
			elif status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				pending_paths.remove_at(index)
		if pending_paths.is_empty():
			queue_free()

	func release_path(path: String) -> bool:
		var index := pending_paths.find(path)
		if index < 0:
			return false
		pending_paths.remove_at(index)
		if pending_paths.is_empty():
			queue_free()
		return true

enum ResourcePointerMode {
	IDLE,
	PENDING,
	PANNING,
	RESOURCE_DRAG,
}

enum TimelineContextAction {
	ADD_DIALOG_LEFT = 1,
	ADD_DIALOG_RIGHT,
	COPY,
	PASTE,
	DELETE,
}

enum TimelineTrimEdge {
	NONE,
	LEFT,
	RIGHT,
}

var _test_ui: Control
var _test_title: Label
var _save_state_label: Label
var _validation_button: Button
var _test_run_button: Button
var _validation_popup: PopupPanel
var _validation_list: VBoxContainer

var _resource_tab_buttons: Dictionary = {}
var _resource_search: LineEdit
var _resource_header_add_button: Button
var _resource_scroll: ScrollContainer
var _resource_scroll_indicator: OverlayVerticalScrollIndicator
var _resource_grid: GridContainer
var _expression_separator: HSeparator
var _expression_header: Label
var _expression_view: Control
var _expression_empty_label: Label
var _expression_scroll: ScrollContainer
var _expression_scroll_indicator: OverlayVerticalScrollIndicator
var _expression_grid: GridContainer
var _active_resource_tab := "character"
var _selected_resource_character := ""
var _character_entries: Array = []
var _background_entries: Array = []
var _music_entries: Array = []
var _expanded_background_folder := ""
var _background_root_scroll := 0
var _background_page_entries: Array = []
var _background_page_loaded := 0
var _background_page_append_pending := false
var _background_page_append_request_generation := -1
var _background_view_generation := 0
var _background_thumbnail_pending_paths: Array[String] = []
var _background_thumbnail_queued: Dictionary = {}
var _background_thumbnail_active: Dictionary = {}
var _background_thumbnail_retry_counts: Dictionary = {}
var _background_thumbnail_targets: Dictionary = {}
var _background_thumbnail_signatures: Dictionary = {}
var _background_thumbnail_lru: Array[String] = []
var _background_thumbnail_persist_queue: Array[Dictionary] = []
var _background_thumbnail_persist_queued: Dictionary = {}
var _background_cache_maintenance_due_msec := 0
var _background_cache_maintenance_done := false
var _resource_search_request_id := 0
var _resource_search_signal_suppressed := false
var _resource_pointer_mode := ResourcePointerMode.IDLE
var _resource_pan_scroll: ScrollContainer
var _resource_pan_origin := Vector2.ZERO
var _resource_pan_start_value := 0.0
var _resource_pan_last_position := Vector2.ZERO
var _resource_pan_last_time_usec := 0
var _resource_scroll_position := 0.0
var _resource_scroll_velocity := 0.0
var _resource_click_suppressed_until_msec := 0

var _preview_container: SubViewportContainer
var _timeline_surface: TimelineSurface
var _timeline_overlay: TimelineOverlay
var _timeline_scroll: ScrollContainer
var _timeline_scroll_indicator: OverlayScrollIndicator
var _timeline_cards: Dictionary = {}
var _timeline_layout: Dictionary = {}
var _active_timeline_drag_preview: Control
var _timeline_click_suppressed_until_msec := 0
var _timeline_drag_in_progress := false
var _timeline_pan_active := false
var _timeline_pan_origin_x := 0.0
var _timeline_pan_start_scroll := 0.0
var _timeline_trim_active := false
var _timeline_trim_block: ScriptBlock = null
var _timeline_trim_edge := TimelineTrimEdge.NONE
var _timeline_trim_original_start := -1
var _timeline_trim_original_end := -1
var _timeline_trim_preview_start := -1
var _timeline_trim_preview_end := -1
var _timeline_trim_card: Button = null
var _timeline_trim_handle: Control = null
var _timeline_trim_previous_positions: Dictionary = {}
var _timeline_context_menu: PopupMenu
var _timeline_context_block: ScriptBlock = null
var _timeline_clipboard: Dictionary = {}
var _selected_test_index := -1

var _property_content: VBoxContainer
var _history_content: VBoxContainer
var _history_entries: Array[Dictionary] = []
var _notice_dialog: AcceptDialog
var _active_property_control: Control = null
var _active_property_block: ScriptBlock = null
var _active_property_key := ""
var _active_property_label := ""
var _active_property_kind := ""

func _ready() -> void:
	super()
	# NovelInterface 始终使用 1280×720 的逻辑坐标；实际渲染尺寸由新预览容器驱动。
	preview_viewport.size_2d_override = Vector2i(1280, 720)
	preview_viewport.size_2d_override_stretch = true
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	preview_viewport.gui_disable_input = false
	_build_test_editor_ui()
	_attach_preview_viewport()
	_hide_legacy_editor_ui()
	_background_cache_maintenance_due_msec = Time.get_ticks_msec() + 3000
	set_process(true)

func _on_back_button_pressed() -> void:
	_commit_active_property_editor()
	super()

func _exit_tree() -> void:
	# 退场时不再重建时间线；只清理手势状态即可。
	_clear_timeline_trim_state()
	_handoff_background_threaded_loads()
	super()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _timeline_trim_active:
		_cancel_timeline_trim()

func _handoff_background_threaded_loads() -> void:
	if _background_thumbnail_active.is_empty():
		return
	var tree := get_tree()
	if tree == null or tree.root == null or not tree.root.is_inside_tree():
		return
	var paths: Array[String] = []
	for path_any in _background_thumbnail_active.keys():
		paths.append(str(path_any))
	if paths.is_empty():
		return
	var drainer := BackgroundThreadedLoadDrainer.new()
	drainer.name = "BackgroundThreadedLoadDrainer"
	drainer.configure(paths)
	tree.root.add_child(drainer)
	if drainer.is_inside_tree():
		drainer.add_to_group(BACKGROUND_THUMBNAIL_DRAINER_GROUP)
		_background_thumbnail_active.clear()
	else:
		drainer.free()

func _process(delta: float) -> void:
	if _test_run_button:
		_test_run_button.text = "停止" if is_previewing else "运行"
	var thumbnail_finalized := _process_background_thumbnail_queue()
	if not thumbnail_finalized:
		_process_background_thumbnail_persist_queue()
	if not _background_cache_maintenance_done \
		and Time.get_ticks_msec() >= _background_cache_maintenance_due_msec \
		and _background_thumbnail_active.is_empty() \
		and _background_thumbnail_pending_paths.is_empty() \
		and _background_thumbnail_persist_queue.is_empty():
		_run_background_thumbnail_cache_maintenance()
	_process_resource_inertia(delta)
	if _timeline_trim_active and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		# 鼠标在窗口外释放时 Godot 可能收不到 release；按最后一次吸附结果提交。
		_commit_timeline_trim()
	_process_timeline_trim_autoscroll(delta)
	if _timeline_pan_active and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_end_timeline_pan()
	if _resource_pointer_mode in [ResourcePointerMode.PENDING, ResourcePointerMode.PANNING] \
		and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _resource_pointer_mode == ResourcePointerMode.PANNING:
			_finish_resource_pan_gesture()
		else:
			_reset_resource_pointer_gesture()

func _input(event: InputEvent) -> void:
	if _handle_timeline_trim_input(event):
		return
	if _handle_timeline_middle_pan(event):
		return
	_handle_resource_pointer_input(event)
	super(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if _timeline_drag_in_progress:
			_timeline_click_suppressed_until_msec = Time.get_ticks_msec() + 150
			_timeline_drag_in_progress = false
		_clear_timeline_drop_target()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_timeline_trim()
		_end_timeline_pan()
		_reset_resource_pointer_gesture()
		_timeline_drag_in_progress = false
		_clear_timeline_drop_target()

func _handle_timeline_middle_pan(event: InputEvent) -> bool:
	if _timeline_pan_active \
		and event is InputEventMouseButton \
		and event.button_index != MOUSE_BUTTON_MIDDLE:
		# 中键平移是一次独占手势，避免同时触发选择、右键菜单或运行按钮。
		get_viewport().set_input_as_handled()
		return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
		if event.pressed:
			if is_previewing \
				or _timeline_drag_in_progress \
				or _timeline_trim_active \
				or _resource_pointer_mode != ResourcePointerMode.IDLE \
				or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
				or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) \
				or (_timeline_context_menu != null and _timeline_context_menu.visible) \
				or not _is_pointer_over_timeline(event.position):
				return false
			_timeline_pan_active = true
			_timeline_pan_origin_x = event.position.x
			_timeline_pan_start_scroll = float(_timeline_scroll.scroll_horizontal)
		else:
			if not _timeline_pan_active:
				return false
			_end_timeline_pan()
		get_viewport().set_input_as_handled()
		return true
	if event is InputEventMouseMotion and _timeline_pan_active:
		var displacement_x: float = event.position.x - _timeline_pan_origin_x
		_set_timeline_scroll_value(_timeline_pan_start_scroll - displacement_x)
		get_viewport().set_input_as_handled()
		return true
	return false

func _is_pointer_over_timeline(pointer_position: Vector2) -> bool:
	if _timeline_scroll != null and is_instance_valid(_timeline_scroll) and _timeline_scroll.get_global_rect().has_point(pointer_position):
		return true
	return _timeline_scroll_indicator != null \
		and is_instance_valid(_timeline_scroll_indicator) \
		and _timeline_scroll_indicator.get_global_rect().has_point(pointer_position)

func _set_timeline_scroll_value(value: float) -> void:
	if _timeline_scroll == null or not is_instance_valid(_timeline_scroll):
		return
	var scroll_bar := _timeline_scroll.get_h_scroll_bar()
	if scroll_bar == null:
		return
	var maximum := maxf(scroll_bar.min_value, scroll_bar.max_value - scroll_bar.page)
	_timeline_scroll.scroll_horizontal = int(round(clampf(value, scroll_bar.min_value, maximum)))

func _end_timeline_pan() -> void:
	_timeline_pan_active = false
	_timeline_pan_origin_x = 0.0
	_timeline_pan_start_scroll = 0.0

func _handle_timeline_trim_input(event: InputEvent) -> bool:
	if not _timeline_trim_active:
		return false
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_timeline_trim()
		get_viewport().set_input_as_handled()
		return true
	if event is InputEventMouseMotion:
		_update_timeline_trim_preview(event.position)
		get_viewport().set_input_as_handled()
		return true
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and not mouse_event.pressed:
			_commit_timeline_trim()
		get_viewport().set_input_as_handled()
		return true
	return false

func _process_timeline_trim_autoscroll(delta: float) -> void:
	if not _timeline_trim_active \
		or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
		or _timeline_scroll == null \
		or not is_instance_valid(_timeline_scroll):
		return
	var viewport_rect := _timeline_scroll.get_global_rect()
	var pointer := get_viewport().get_mouse_position()
	if pointer.y < viewport_rect.position.y or pointer.y > viewport_rect.end.y:
		return
	var direction := 0.0
	if pointer.x < viewport_rect.position.x + TIMELINE_TRIM_EDGE_SCROLL_ZONE:
		direction = -1.0
	elif pointer.x > viewport_rect.end.x - TIMELINE_TRIM_EDGE_SCROLL_ZONE:
		direction = 1.0
	if is_zero_approx(direction):
		return
	var previous_scroll := _timeline_scroll.scroll_horizontal
	_set_timeline_scroll_value(float(previous_scroll) + direction * TIMELINE_TRIM_EDGE_SCROLL_SPEED * delta)
	if _timeline_scroll.scroll_horizontal != previous_scroll:
		_update_timeline_trim_preview(pointer)

func _update_timeline_trim_preview(pointer_position: Vector2) -> void:
	if not _timeline_trim_active \
		or _timeline_trim_block == null \
		or _timeline_surface == null \
		or not is_instance_valid(_timeline_trim_card):
		return
	var local_x := pointer_position.x - _timeline_surface.get_global_rect().position.x
	var boundary := roundi((local_x - TIMELINE_START_X) / TIMELINE_STEP)
	var limits := _timeline_trim_limits(_timeline_trim_block)
	if limits.is_empty():
		return
	if _timeline_trim_edge == TimelineTrimEdge.LEFT:
		_timeline_trim_preview_start = clampi(
			boundary,
			int(limits.get("minimum_start", 0)),
			_timeline_trim_preview_end - 1
		)
	elif _timeline_trim_edge == TimelineTrimEdge.RIGHT:
		_timeline_trim_preview_end = clampi(
			boundary,
			_timeline_trim_preview_start + 1,
			int(limits.get("maximum_end", _timeline_anchor_count()))
		)
	else:
		return
	var row := _timeline_row_for_block(_timeline_trim_block.block_type)
	_timeline_trim_card.position.x = TIMELINE_START_X + float(_timeline_trim_preview_start) * TIMELINE_STEP
	_timeline_trim_card.size.x = maxf(
		1.0,
		float(_timeline_trim_preview_end - _timeline_trim_preview_start) * TIMELINE_STEP - 1.0
	)
	if _timeline_overlay != null and is_instance_valid(_timeline_overlay):
		_timeline_overlay.set_trim_preview(row, _timeline_trim_preview_start, _timeline_trim_preview_end)

func _commit_timeline_trim() -> void:
	if not _timeline_trim_active or _timeline_trim_block == null:
		_cancel_timeline_trim()
		return
	var block := _timeline_trim_block
	var start := _timeline_trim_preview_start
	var end := _timeline_trim_preview_end
	var previous_positions := _timeline_trim_previous_positions.duplicate()
	var changed := start != _timeline_trim_original_start or end != _timeline_trim_original_end
	_clear_timeline_trim_state()
	if not changed:
		_rebuild_timeline()
		if script_blocks.has(block):
			_select_test_block(script_blocks.find(block))
		return
	_apply_timeline_clip_range_transaction(block, start, end, previous_positions, "调整%s范围" % _get_block_type_name(block.block_type))

func _cancel_timeline_trim() -> void:
	if not _timeline_trim_active:
		return
	var block := _timeline_trim_block
	_clear_timeline_trim_state()
	if _timeline_surface != null and is_instance_valid(_timeline_surface):
		_rebuild_timeline()
		if block != null and script_blocks.has(block):
			_select_test_block(script_blocks.find(block))

func _clear_timeline_trim_state() -> void:
	if _timeline_overlay != null and is_instance_valid(_timeline_overlay):
		_timeline_overlay.set_trim_preview(-1, -1, -1)
	_set_timeline_trim_handle_active(_timeline_trim_handle, false)
	_timeline_trim_active = false
	_timeline_trim_block = null
	_timeline_trim_edge = TimelineTrimEdge.NONE
	_timeline_trim_original_start = -1
	_timeline_trim_original_end = -1
	_timeline_trim_preview_start = -1
	_timeline_trim_preview_end = -1
	_timeline_trim_card = null
	_timeline_trim_handle = null
	_timeline_trim_previous_positions.clear()

func _handle_resource_pointer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		if _resource_scroll_at_pointer(event.position) != null:
			_stop_resource_inertia()
	elif event is InputEventPanGesture:
		if _resource_scroll_at_pointer(event.position) != null:
			_stop_resource_inertia()

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var target_scroll := _resource_scroll_at_pointer(event.position)
			if target_scroll == null:
				_reset_resource_pointer_gesture()
				return
			_reset_resource_pointer_gesture()
			_resource_pointer_mode = ResourcePointerMode.PENDING
			_resource_pan_scroll = target_scroll
			_resource_pan_origin = event.position
			_resource_pan_start_value = float(target_scroll.scroll_vertical)
			_resource_pan_last_position = event.position
			_resource_pan_last_time_usec = Time.get_ticks_usec()
			_resource_scroll_position = _resource_pan_start_value
		elif _resource_pointer_mode == ResourcePointerMode.PANNING:
			_resource_click_suppressed_until_msec = Time.get_ticks_msec() + 150
			_finish_resource_pan_gesture()
		elif _resource_pointer_mode == ResourcePointerMode.RESOURCE_DRAG:
			_resource_click_suppressed_until_msec = Time.get_ticks_msec() + 150
			_reset_resource_pointer_gesture()
		else:
			_reset_resource_pointer_gesture()
		return

	if not (event is InputEventMouseMotion):
		return
	if _resource_pointer_mode not in [ResourcePointerMode.PENDING, ResourcePointerMode.PANNING]:
		return
	if _resource_pan_scroll == null or not is_instance_valid(_resource_pan_scroll):
		_reset_resource_pointer_gesture()
		return

	var displacement: Vector2 = event.position - _resource_pan_origin
	if _resource_pointer_mode == ResourcePointerMode.PENDING:
		if displacement.length() < RESOURCE_PAN_THRESHOLD:
			return
		var scroll_bar := _resource_pan_scroll.get_v_scroll_bar()
		var can_pan := scroll_bar != null and scroll_bar.max_value > scroll_bar.page + 0.5
		if not can_pan or absf(displacement.y) < absf(displacement.x) * RESOURCE_PAN_VERTICAL_BIAS:
			_resource_pointer_mode = ResourcePointerMode.RESOURCE_DRAG
			_resource_pan_scroll = null
			_resource_click_suppressed_until_msec = Time.get_ticks_msec() + 150
			return
		_resource_pointer_mode = ResourcePointerMode.PANNING

	_resource_click_suppressed_until_msec = Time.get_ticks_msec() + 150
	_sample_resource_pan_velocity(event.position)
	_resource_scroll_position = _set_resource_scroll_value(_resource_pan_scroll, _resource_pan_start_value - displacement.y)
	get_viewport().set_input_as_handled()

func _resource_scroll_at_pointer(pointer_position: Vector2) -> ScrollContainer:
	for scroll_any in [_expression_scroll, _resource_scroll]:
		var scroll := scroll_any as ScrollContainer
		if scroll == null or not is_instance_valid(scroll) or not scroll.is_visible_in_tree():
			continue
		if scroll.get_global_rect().has_point(pointer_position):
			return scroll
	return null

func _set_resource_scroll_value(scroll: ScrollContainer, value: float) -> float:
	var scroll_bar := scroll.get_v_scroll_bar()
	var maximum := maxf(0.0, scroll_bar.max_value - scroll_bar.page) if scroll_bar else 0.0
	var clamped := clampf(value, 0.0, maximum)
	scroll.scroll_vertical = int(round(clamped))
	return clamped

func _sample_resource_pan_velocity(pointer_position: Vector2) -> void:
	var now_usec := Time.get_ticks_usec()
	if _resource_pan_last_time_usec <= 0:
		_resource_pan_last_position = pointer_position
		_resource_pan_last_time_usec = now_usec
		return
	var elapsed := float(now_usec - _resource_pan_last_time_usec) / 1000000.0
	if elapsed <= 0.0001:
		return
	var sample_velocity := -(pointer_position.y - _resource_pan_last_position.y) / elapsed
	sample_velocity = clampf(sample_velocity, -RESOURCE_INERTIA_MAX_SPEED, RESOURCE_INERTIA_MAX_SPEED)
	var response := 1.0 - exp(-RESOURCE_VELOCITY_RESPONSE * elapsed)
	_resource_scroll_velocity = lerpf(_resource_scroll_velocity, sample_velocity, response)
	_resource_pan_last_position = pointer_position
	_resource_pan_last_time_usec = now_usec

func _finish_resource_pan_gesture() -> void:
	if _resource_pointer_mode != ResourcePointerMode.PANNING:
		_reset_resource_pointer_gesture()
		return
	var now_usec := Time.get_ticks_usec()
	if _resource_pan_last_time_usec <= 0 or now_usec - _resource_pan_last_time_usec > RESOURCE_RELEASE_SAMPLE_TIMEOUT_USEC:
		_resource_scroll_velocity = 0.0
	if absf(_resource_scroll_velocity) < RESOURCE_INERTIA_STOP_SPEED:
		_resource_scroll_velocity = 0.0
	_reset_resource_pointer_gesture(false)

func _process_resource_inertia(delta: float) -> void:
	if _resource_pointer_mode != ResourcePointerMode.IDLE or absf(_resource_scroll_velocity) < RESOURCE_INERTIA_STOP_SPEED:
		if _resource_pointer_mode == ResourcePointerMode.IDLE and absf(_resource_scroll_velocity) < RESOURCE_INERTIA_STOP_SPEED:
			_resource_scroll_velocity = 0.0
		return
	if _resource_pan_scroll == null or not is_instance_valid(_resource_pan_scroll) or not _resource_pan_scroll.is_visible_in_tree():
		_stop_resource_inertia()
		return
	var scroll_bar := _resource_pan_scroll.get_v_scroll_bar()
	if scroll_bar == null or scroll_bar.max_value <= scroll_bar.page + 0.5:
		_stop_resource_inertia()
		return
	var safe_delta := minf(delta, 0.05)
	var old_velocity := _resource_scroll_velocity
	var damping := exp(-RESOURCE_INERTIA_FRICTION * safe_delta)
	var new_velocity := old_velocity * damping
	var distance := old_velocity * (1.0 - damping) / RESOURCE_INERTIA_FRICTION
	var requested_position := _resource_scroll_position + distance
	var actual_position := _set_resource_scroll_value(_resource_pan_scroll, requested_position)
	_resource_scroll_position = actual_position
	var hit_boundary := not is_equal_approx(actual_position, requested_position)
	_resource_scroll_velocity = 0.0 if hit_boundary or absf(new_velocity) < RESOURCE_INERTIA_STOP_SPEED else new_velocity

func _stop_resource_inertia() -> void:
	_resource_scroll_velocity = 0.0
	_resource_scroll_position = 0.0
	_resource_pan_scroll = null

func _reset_resource_pointer_gesture(stop_inertia: bool = true) -> void:
	_resource_pointer_mode = ResourcePointerMode.IDLE
	_resource_pan_origin = Vector2.ZERO
	_resource_pan_start_value = 0.0
	_resource_pan_last_position = Vector2.ZERO
	_resource_pan_last_time_usec = 0
	if stop_inertia:
		_stop_resource_inertia()

func load_project(path: String) -> void:
	super(path)
	_cancel_background_view_requests()
	_test_title.text = str(project_config.get("project_name", "未命名剧情节")).replace(" - ", " · ")
	_save_state_label.text = "已保存"
	_collect_resource_entries()
	_selected_resource_character = ""
	_expanded_background_folder = ""
	_background_root_scroll = 0
	_populate_resource_grid()
	_refresh_expression_area()
	_rebuild_timeline()
	_refresh_validation_badge()
	_add_history("打开剧情节")
	if not script_blocks.is_empty():
		_select_test_block(0)
	else:
		_refresh_property_panel()

func _hide_legacy_editor_ui() -> void:
	var legacy_top := get_node_or_null("TopBar") as Control
	var legacy_main := get_node_or_null("MainContainer") as Control
	if legacy_top:
		legacy_top.visible = false
		legacy_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if legacy_main:
		legacy_main.visible = false
		legacy_main.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var legacy_background := get_node_or_null("Background") as ColorRect
	if legacy_background:
		legacy_background.color = COLOR_CANVAS

func _build_test_editor_ui() -> void:
	_test_ui = MarginContainer.new()
	_test_ui.name = "TestEditorUI"
	_test_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_test_ui.add_theme_constant_override("margin_left", 0)
	_test_ui.add_theme_constant_override("margin_top", 0)
	_test_ui.add_theme_constant_override("margin_right", 0)
	_test_ui.add_theme_constant_override("margin_bottom", 0)
	var test_theme := Theme.new()
	test_theme.default_font = TEST_UI_FONT
	test_theme.default_font_size = 16
	_test_ui.theme = test_theme
	add_child(_test_ui)

	var root_column := VBoxContainer.new()
	root_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_column.add_theme_constant_override("separation", 0)
	_test_ui.add_child(root_column)

	root_column.add_child(_build_test_top_bar())
	root_column.add_child(_new_divider(false))

	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	root_column.add_child(body)

	body.add_child(_build_resource_dock())
	body.add_child(_new_divider(true))
	body.add_child(_build_workspace())
	body.add_child(_new_divider(true))
	body.add_child(_build_right_dock())
	_build_validation_popup()
	_build_notice_dialog()
	_build_timeline_context_menu(test_theme)

func _build_test_top_bar() -> Control:
	var panel := _new_panel(COLOR_SURFACE, COLOR_LINE)
	panel.custom_minimum_size = Vector2(0, 52)

	var margin := _new_margin(8, 4, 8, 4)
	panel.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	var back := Button.new()
	back.text = "‹  返回"
	back.custom_minimum_size = Vector2(92, 38)
	_configure_flat_button(back)
	back.pressed.connect(_on_back_button_pressed)
	row.add_child(back)

	var beta_label := Label.new()
	beta_label.text = "测试版"
	beta_label.add_theme_color_override("font_color", COLOR_CYAN)
	beta_label.add_theme_font_size_override("font_size", 13)
	beta_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(beta_label)

	_test_title = Label.new()
	_test_title.text = "未加载剧情节"
	_test_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_test_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_test_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_test_title.add_theme_color_override("font_color", COLOR_TEXT)
	_test_title.add_theme_font_size_override("font_size", 21)
	row.add_child(_test_title)

	_save_state_label = Label.new()
	_save_state_label.text = "等待加载"
	_save_state_label.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	_save_state_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_save_state_label)

	_validation_button = Button.new()
	_validation_button.text = "0"
	_validation_button.tooltip_text = "查看校验问题"
	_validation_button.custom_minimum_size = Vector2(38, 34)
	_configure_validation_button(_validation_button, false)
	_validation_button.pressed.connect(_show_validation_popup)
	row.add_child(_validation_button)

	_test_run_button = Button.new()
	_test_run_button.text = "运行"
	_test_run_button.custom_minimum_size = Vector2(86, 38)
	_configure_primary_button(_test_run_button)
	_test_run_button.pressed.connect(_on_test_run_pressed)
	row.add_child(_test_run_button)
	return panel

func _build_resource_dock() -> Control:
	var panel := _new_panel(COLOR_SURFACE, COLOR_LINE)
	panel.custom_minimum_size = Vector2(LEFT_DOCK_WIDTH, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var margin := _new_margin(6, 4, 6, 4)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 4)
	margin.add_child(column)

	column.add_child(_section_title("资源"))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 0)
	column.add_child(tabs)
	for tab_data in [
		{"key": "character", "text": "角色"},
		{"key": "background", "text": "背景"},
		{"key": "music", "text": "音乐"},
	]:
		var tab := Button.new()
		tab.text = str(tab_data["text"])
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.custom_minimum_size = Vector2(0, 36)
		_configure_tab_button(tab)
		tab.pressed.connect(_on_resource_tab_pressed.bind(str(tab_data["key"])))
		tabs.add_child(tab)
		_resource_tab_buttons[str(tab_data["key"])] = tab

	var search_row := HBoxContainer.new()
	search_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_row.add_theme_constant_override("separation", 4)
	column.add_child(search_row)

	_resource_search = LineEdit.new()
	_resource_search.placeholder_text = "搜索资源..."
	_resource_search.clear_button_enabled = true
	_resource_search.custom_minimum_size = Vector2(0, 36)
	_resource_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_configure_line_edit(_resource_search)
	_resource_search.text_changed.connect(_on_resource_search_changed)
	search_row.add_child(_resource_search)

	_resource_header_add_button = Button.new()
	_resource_header_add_button.text = "＋"
	_resource_header_add_button.custom_minimum_size = Vector2(36, 36)
	_resource_header_add_button.tooltip_text = "添加角色"
	_resource_header_add_button.add_theme_font_size_override("font_size", 20)
	_configure_flat_button(_resource_header_add_button)
	_resource_header_add_button.add_theme_color_override("font_color", COLOR_CYAN)
	_resource_header_add_button.add_theme_color_override("font_hover_color", COLOR_CYAN.lightened(0.16))
	_resource_header_add_button.pressed.connect(_on_resource_header_add_pressed)
	search_row.add_child(_resource_header_add_button)

	var resource_view := Control.new()
	resource_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resource_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(resource_view)
	_resource_scroll = ScrollContainer.new()
	_resource_scroll.anchor_right = 1.0
	_resource_scroll.anchor_bottom = 1.0
	_resource_scroll.offset_right = -RESOURCE_SCROLL_GUTTER
	_resource_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_resource_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	resource_view.add_child(_resource_scroll)
	_resource_grid = GridContainer.new()
	_resource_grid.columns = 3
	_resource_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_resource_grid.add_theme_constant_override("h_separation", 4)
	_resource_grid.add_theme_constant_override("v_separation", 4)
	_resource_scroll.add_child(_resource_grid)
	_resource_scroll.get_v_scroll_bar().value_changed.connect(_on_resource_scroll_changed)
	_resource_scroll_indicator = OverlayVerticalScrollIndicator.new()
	_resource_scroll_indicator.anchor_left = 1.0
	_resource_scroll_indicator.anchor_top = 0.0
	_resource_scroll_indicator.anchor_right = 1.0
	_resource_scroll_indicator.anchor_bottom = 1.0
	_resource_scroll_indicator.offset_left = -RESOURCE_SCROLL_GUTTER
	_resource_scroll_indicator.offset_right = 0.0
	_resource_scroll_indicator.z_index = 20
	_resource_scroll_indicator.setup(_resource_scroll.get_v_scroll_bar())
	resource_view.add_child(_resource_scroll_indicator)

	_expression_separator = HSeparator.new()
	_expression_separator.add_theme_stylebox_override("separator", _line_style())
	column.add_child(_expression_separator)
	_expression_header = Label.new()
	_expression_header.text = "表情"
	_expression_header.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	column.add_child(_expression_header)
	_expression_view = Control.new()
	_expression_view.custom_minimum_size = Vector2(0, 200)
	column.add_child(_expression_view)
	_expression_empty_label = Label.new()
	_expression_empty_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_expression_empty_label.text = "选择上方角色后显示对应表情"
	_expression_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_expression_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_expression_empty_label.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	_expression_empty_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_expression_empty_label.z_index = 1
	_expression_view.add_child(_expression_empty_label)
	_expression_scroll = ScrollContainer.new()
	_expression_scroll.anchor_right = 1.0
	_expression_scroll.anchor_bottom = 1.0
	_expression_scroll.offset_right = -RESOURCE_SCROLL_GUTTER
	_expression_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_expression_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_expression_view.add_child(_expression_scroll)
	_expression_grid = GridContainer.new()
	_expression_grid.columns = 3
	_expression_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_expression_grid.add_theme_constant_override("h_separation", 4)
	_expression_grid.add_theme_constant_override("v_separation", 4)
	_expression_scroll.add_child(_expression_grid)
	_expression_scroll_indicator = OverlayVerticalScrollIndicator.new()
	_expression_scroll_indicator.anchor_left = 1.0
	_expression_scroll_indicator.anchor_top = 0.0
	_expression_scroll_indicator.anchor_right = 1.0
	_expression_scroll_indicator.anchor_bottom = 1.0
	_expression_scroll_indicator.offset_left = -RESOURCE_SCROLL_GUTTER
	_expression_scroll_indicator.offset_right = 0.0
	_expression_scroll_indicator.z_index = 20
	_expression_scroll_indicator.setup(_expression_scroll.get_v_scroll_bar())
	_expression_view.add_child(_expression_scroll_indicator)
	_refresh_expression_area()
	_update_resource_tab_visuals()
	return panel

func _build_workspace() -> Control:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 0)

	var preview_panel := _new_panel(Color("080c10"), COLOR_LINE)
	preview_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var preview_margin := _new_margin(0, 0, 0, 0)
	preview_panel.add_child(preview_margin)
	var preview_aspect := AspectRatioContainer.new()
	preview_aspect.ratio = 16.0 / 9.0
	preview_aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	preview_aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_margin.add_child(preview_aspect)
	_preview_container = SubViewportContainer.new()
	_preview_container.name = "RuntimePreview"
	_preview_container.stretch = true
	_preview_container.stretch_shrink = 1
	_preview_container.mouse_target = false
	_preview_container.mouse_filter = Control.MOUSE_FILTER_STOP
	_preview_container.focus_mode = Control.FOCUS_ALL
	_preview_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_aspect.add_child(_preview_container)
	column.add_child(preview_panel)

	column.add_child(_new_divider(false))
	column.add_child(_build_timeline_panel())
	return column


func _attach_preview_viewport() -> void:
	if _preview_container == null or not is_instance_valid(_preview_container):
		push_error("测试版编辑器运行预览容器未初始化")
		return
	if preview_viewport == null or not is_instance_valid(preview_viewport):
		push_error("测试版编辑器运行视口未初始化")
		return
	if preview_viewport.get_parent() != _preview_container:
		preview_viewport.reparent(_preview_container, false)
	preview_viewport.size_2d_override = Vector2i(1280, 720)
	preview_viewport.size_2d_override_stretch = true
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	preview_viewport.gui_disable_input = false

func _build_timeline_panel() -> Control:
	var panel := _new_panel(COLOR_SURFACE, COLOR_LINE)
	panel.custom_minimum_size = Vector2(0, TIMELINE_HEIGHT)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin := _new_margin(4, 2, 4, 2)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 2)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0, 26)
	column.add_child(header)
	var title := _section_title("脚本序列")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var sequence_hint := Label.new()
	sequence_hint.text = "按剧情步骤排列"
	sequence_hint.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	sequence_hint.add_theme_font_size_override("font_size", 12)
	header.add_child(sequence_hint)

	var timeline_body := HBoxContainer.new()
	timeline_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	timeline_body.add_theme_constant_override("separation", 0)
	column.add_child(timeline_body)
	timeline_body.add_child(_build_track_labels())

	var timeline_view := Control.new()
	timeline_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	timeline_body.add_child(timeline_view)

	_timeline_scroll = ScrollContainer.new()
	_timeline_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_timeline_scroll.offset_bottom = -TIMELINE_SCROLL_GUTTER
	_timeline_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_timeline_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	timeline_view.add_child(_timeline_scroll)
	_timeline_surface = TimelineSurface.new()
	_timeline_surface.cell_width = TIMELINE_STEP
	_timeline_surface.compact_cell_width = TIMELINE_COMPACT_CELL_WIDTH
	_timeline_surface.start_x = TIMELINE_START_X
	_timeline_surface.surface_height = TIMELINE_SURFACE_HEIGHT
	_timeline_surface.custom_minimum_size = Vector2(900, TIMELINE_SURFACE_HEIGHT)
	_bind_timeline_drop_target(_timeline_surface)
	_timeline_scroll.add_child(_timeline_surface)

	_timeline_scroll_indicator = OverlayScrollIndicator.new()
	_timeline_scroll_indicator.anchor_left = 0.0
	_timeline_scroll_indicator.anchor_top = 1.0
	_timeline_scroll_indicator.anchor_right = 1.0
	_timeline_scroll_indicator.anchor_bottom = 1.0
	_timeline_scroll_indicator.offset_top = -TIMELINE_SCROLL_GUTTER
	_timeline_scroll_indicator.offset_bottom = 0.0
	_timeline_scroll_indicator.z_index = 20
	_timeline_scroll_indicator.setup(_timeline_scroll.get_h_scroll_bar())
	timeline_view.add_child(_timeline_scroll_indicator)
	return panel

func _build_track_labels() -> Control:
	var labels := PanelContainer.new()
	labels.custom_minimum_size = Vector2(TIMELINE_TRACK_LABEL_WIDTH, TIMELINE_SURFACE_HEIGHT + TIMELINE_SCROLL_GUTTER)
	var label_style := _make_timeline_cell_style(Color("0d1319"), COLOR_LINE)
	label_style.set_border_width_all(0)
	label_style.content_margin_left = 0
	label_style.content_margin_top = 0
	label_style.content_margin_right = 0
	label_style.content_margin_bottom = 0
	labels.add_theme_stylebox_override("panel", label_style)
	var label_layer := Control.new()
	label_layer.custom_minimum_size = Vector2(TIMELINE_TRACK_LABEL_WIDTH, TIMELINE_SURFACE_HEIGHT)
	labels.add_child(label_layer)
	for row in range(TIMELINE_ROW_Y.size()):
		_add_positioned_label(
			label_layer,
			_track_name_for_row(row),
			Rect2(0.0, TIMELINE_ROW_Y[row], TIMELINE_TRACK_LABEL_WIDTH, TIMELINE_ROW_HEIGHT),
			12,
			COLOR_TEXT if row in [0, 3, 4] else COLOR_TEXT_MUTED
		)
	for y in [0.0, 42.0, 84.0, 126.0, 168.0, TIMELINE_SURFACE_HEIGHT - 1.0]:
		var line := ColorRect.new()
		line.color = COLOR_LINE
		line.position = Vector2(0, y)
		line.size = Vector2(TIMELINE_TRACK_LABEL_WIDTH, 1)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label_layer.add_child(line)
	return labels

func _build_right_dock() -> Control:
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(RIGHT_DOCK_WIDTH, 0)
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 0)

	var property_panel := _new_panel(COLOR_SURFACE, COLOR_LINE)
	property_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var property_margin := _new_margin(6, 4, 6, 4)
	property_panel.add_child(property_margin)
	var property_column := VBoxContainer.new()
	property_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	property_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	property_column.add_theme_constant_override("separation", 4)
	property_margin.add_child(property_column)
	property_column.add_child(_section_title("属性"))
	var property_scroll := ScrollContainer.new()
	property_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	property_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	property_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	property_column.add_child(property_scroll)
	_property_content = VBoxContainer.new()
	_property_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_property_content.add_theme_constant_override("separation", 4)
	property_scroll.add_child(_property_content)
	column.add_child(property_panel)

	column.add_child(_new_divider(false))
	var history_panel := _new_panel(COLOR_SURFACE, COLOR_LINE)
	history_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var history_margin := _new_margin(6, 4, 6, 4)
	history_panel.add_child(history_margin)
	var history_column := VBoxContainer.new()
	history_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	history_column.add_theme_constant_override("separation", 4)
	history_margin.add_child(history_column)
	history_column.add_child(_section_title("历史记录"))
	var history_scroll := ScrollContainer.new()
	history_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	history_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	history_column.add_child(history_scroll)
	_history_content = VBoxContainer.new()
	_history_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_history_content.add_theme_constant_override("separation", 0)
	history_scroll.add_child(_history_content)
	column.add_child(history_panel)
	return column

func _build_validation_popup() -> void:
	_validation_popup = PopupPanel.new()
	_validation_popup.title = "校验问题"
	add_child(_validation_popup)
	var margin := _new_margin(14, 14, 14, 14)
	margin.custom_minimum_size = Vector2(420, 300)
	_validation_popup.add_child(margin)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	column.add_child(_section_title("校验问题"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_validation_list = VBoxContainer.new()
	_validation_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_validation_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_validation_list)

func _build_notice_dialog() -> void:
	_notice_dialog = AcceptDialog.new()
	_notice_dialog.title = "测试版编辑器"
	_notice_dialog.ok_button_text = "知道了"
	add_child(_notice_dialog)

func _build_timeline_context_menu(menu_theme: Theme) -> void:
	_timeline_context_menu = PopupMenu.new()
	_timeline_context_menu.name = "TimelineContextMenu"
	_timeline_context_menu.theme = menu_theme
	_timeline_context_menu.add_item("左侧添加对话", TimelineContextAction.ADD_DIALOG_LEFT)
	_timeline_context_menu.add_item("右侧添加对话", TimelineContextAction.ADD_DIALOG_RIGHT)
	_timeline_context_menu.add_separator()
	_timeline_context_menu.add_item("复制", TimelineContextAction.COPY)
	_timeline_context_menu.add_item("粘贴", TimelineContextAction.PASTE)
	_timeline_context_menu.add_separator()
	_timeline_context_menu.add_item("删除", TimelineContextAction.DELETE)
	_timeline_context_menu.id_pressed.connect(_on_timeline_context_action)
	add_child(_timeline_context_menu)

func _new_panel(background_color: Color, _border_color: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var shell_style := StyleBoxFlat.new()
	shell_style.bg_color = background_color
	shell_style.content_margin_left = 0
	shell_style.content_margin_top = 0
	shell_style.content_margin_right = 0
	shell_style.content_margin_bottom = 0
	panel.add_theme_stylebox_override("panel", shell_style)
	return panel

func _new_divider(vertical: bool) -> ColorRect:
	var divider := ColorRect.new()
	divider.color = COLOR_LINE
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if vertical:
		divider.custom_minimum_size = Vector2(1, 0)
		divider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		divider.custom_minimum_size = Vector2(0, 1)
		divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return divider

func _new_margin(left: int, top: int, right: int, bottom: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_bottom", bottom)
	return margin

func _make_style(background_color: Color, border_color: Color, radius: int = 5) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background_color
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = border_color
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.content_margin_left = 6
	style.content_margin_top = 3
	style.content_margin_right = 6
	style.content_margin_bottom = 3
	return style

func _line_style() -> StyleBoxLine:
	var style := StyleBoxLine.new()
	style.color = COLOR_LINE
	style.thickness = 1
	return style

func _section_title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", COLOR_TEXT)
	label.add_theme_font_size_override("font_size", 17)
	return label

func _configure_flat_button(button: Button) -> void:
	button.add_theme_color_override("font_color", COLOR_TEXT)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_stylebox_override("normal", _make_style(Color.TRANSPARENT, Color.TRANSPARENT))
	button.add_theme_stylebox_override("hover", _make_style(COLOR_SURFACE_ALT, COLOR_LINE))
	button.add_theme_stylebox_override("pressed", _make_style(COLOR_INPUT, COLOR_CYAN))
	button.focus_mode = Control.FOCUS_NONE

func _configure_primary_button(button: Button) -> void:
	button.add_theme_color_override("font_color", Color("071014"))
	button.add_theme_color_override("font_hover_color", Color("071014"))
	button.add_theme_stylebox_override("normal", _make_style(Color("48b8d3"), Color("48b8d3")))
	button.add_theme_stylebox_override("hover", _make_style(Color("62c4dc"), Color("62c4dc")))
	button.add_theme_stylebox_override("pressed", _make_style(Color("3aa4bd"), Color("3aa4bd")))
	button.focus_mode = Control.FOCUS_NONE

func _configure_validation_button(button: Button, has_issues: bool) -> void:
	var color := COLOR_DANGER if has_issues else COLOR_TEXT_MUTED
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_hover_color", color.lightened(0.12))
	button.add_theme_stylebox_override("normal", _make_style(Color.TRANSPARENT, color, 4))
	button.add_theme_stylebox_override("hover", _make_style(Color(color, 0.08), color, 4))
	button.add_theme_stylebox_override("pressed", _make_style(Color(color, 0.14), color, 4))
	button.focus_mode = Control.FOCUS_NONE

func _configure_tab_button(button: Button) -> void:
	button.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	button.add_theme_color_override("font_hover_color", COLOR_TEXT)
	button.add_theme_color_override("font_pressed_color", COLOR_TEXT)
	button.add_theme_stylebox_override("normal", _make_style(Color.TRANSPARENT, COLOR_LINE, 3))
	button.add_theme_stylebox_override("hover", _make_style(COLOR_SURFACE_ALT, COLOR_LINE_STRONG, 3))
	button.add_theme_stylebox_override("pressed", _make_style(COLOR_INPUT, COLOR_CYAN, 3))
	button.focus_mode = Control.FOCUS_NONE

func _configure_line_edit(line_edit: LineEdit) -> void:
	line_edit.add_theme_color_override("font_color", COLOR_TEXT)
	line_edit.add_theme_color_override("font_placeholder_color", COLOR_TEXT_MUTED)
	line_edit.add_theme_stylebox_override("normal", _make_style(COLOR_INPUT, COLOR_LINE, 4))
	line_edit.add_theme_stylebox_override("focus", _make_style(COLOR_INPUT, COLOR_CYAN, 4))

func _configure_timeline_button(button: Button, selected: bool, compatibility_warning: bool = false) -> void:
	var border := COLOR_CYAN if selected else (COLOR_DANGER if compatibility_warning else COLOR_LINE_STRONG)
	var background := Color("11212a") if selected else COLOR_SURFACE_ALT
	var normal_border_width := 1 if selected or compatibility_warning else 0
	button.add_theme_color_override("font_color", COLOR_TEXT)
	button.add_theme_color_override("font_hover_color", COLOR_TEXT)
	button.add_theme_color_override("font_pressed_color", COLOR_TEXT)
	button.add_theme_font_size_override("font_size", 12)
	button.add_theme_stylebox_override("normal", _make_timeline_cell_style(background, border, normal_border_width))
	button.add_theme_stylebox_override("hover", _make_timeline_cell_style(background.lightened(0.04), COLOR_CYAN))
	button.add_theme_stylebox_override("pressed", _make_timeline_cell_style(COLOR_INPUT, COLOR_CYAN))
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

func _make_timeline_cell_style(background: Color, border: Color, border_width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.corner_radius_top_left = 0
	style.corner_radius_top_right = 0
	style.corner_radius_bottom_left = 0
	style.corner_radius_bottom_right = 0
	style.content_margin_left = 5
	style.content_margin_right = 5
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	return style

func _add_positioned_label(parent: Control, text: String, rect: Rect2, font_size: int, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)

func _collect_resource_entries() -> void:
	_character_entries.clear()
	_background_entries.clear()
	_music_entries.clear()

	var character_names: Array[String] = []
	for entry_name: String in DirAccess.get_files_at("res://scenes/character"):
		var normalized := _normalize_listed_file_name(entry_name)
		if normalized.to_lower().ends_with(".tscn"):
			character_names.append(normalized.trim_suffix(".tscn"))
	character_names.sort()
	for character_name in character_names:
		_character_entries.append({"display": character_name, "key": character_name})
	for custom_entry_any in _get_custom_character_entries():
		if typeof(custom_entry_any) == TYPE_DICTIONARY:
			var custom_entry := custom_entry_any as Dictionary
			_character_entries.append({
				"display": str(custom_entry.get("display", "自定义角色")),
				"key": str(custom_entry.get("full_path", "")),
			})

	var index := _get_resource_index()
	var backgrounds_any: Variant = index.get("backgrounds", {})
	if typeof(backgrounds_any) == TYPE_DICTIONARY:
		var backgrounds := backgrounds_any as Dictionary
		var base_dir := str(backgrounds.get("base_dir", "res://assets/images/bg/"))
		for file_any in backgrounds.get("root", []):
			var file_name := str(file_any)
			_background_entries.append({
				"display": file_name.get_basename(),
				"key": base_dir + file_name,
				"folder": "根目录",
			})
		var folders_any: Variant = backgrounds.get("folders", {})
		if typeof(folders_any) == TYPE_DICTIONARY:
			var folders := folders_any as Dictionary
			for folder_any in folders.keys():
				var folder := str(folder_any)
				for file_any in folders.get(folder, []):
					var file_name := str(file_any)
					_background_entries.append({
						"display": file_name.get_basename(),
						"key": base_dir + folder + "/" + file_name,
						"folder": folder,
					})
	for custom_background_any in _get_custom_background_tab_entries():
		if typeof(custom_background_any) == TYPE_DICTIONARY:
			var custom_background := custom_background_any as Dictionary
			_background_entries.append({
				"display": str(custom_background.get("display", "自定义背景")),
				"key": str(custom_background.get("full_path", "")),
				"folder": "自定义",
			})

	var music_any: Variant = index.get("music", {})
	if typeof(music_any) == TYPE_DICTIONARY:
		var music := music_any as Dictionary
		var music_base := str(music.get("base_dir", "res://assets/audio/music/"))
		for file_any in music.get("files", []):
			var file_name := str(file_any)
			_music_entries.append({"display": file_name.get_basename(), "key": music_base + file_name})
	for custom_music_any in _get_custom_music_entries():
		if typeof(custom_music_any) == TYPE_DICTIONARY:
			var custom_music := custom_music_any as Dictionary
			_music_entries.append({
				"display": str(custom_music.get("display", "自定义音乐")),
				"key": str(custom_music.get("full_path", "")),
			})

func _on_resource_tab_pressed(tab_key: String) -> void:
	if _active_resource_tab == tab_key:
		return
	_reset_resource_pointer_gesture()
	_resource_search_request_id += 1
	if _active_resource_tab == "music" and tab_key != "music":
		_stop_music_preview()
	_active_resource_tab = tab_key
	_set_resource_search_text("")
	_update_resource_tab_visuals()
	_populate_resource_grid()
	_refresh_expression_area()

func _on_resource_search_changed(_text: String) -> void:
	if _resource_search_signal_suppressed:
		return
	_reset_resource_pointer_gesture()
	if _active_resource_tab == "music":
		_stop_music_preview()
	_resource_search_request_id += 1
	_debounce_resource_search(_resource_search_request_id)

func _debounce_resource_search(request_id: int) -> void:
	await get_tree().create_timer(RESOURCE_SEARCH_DEBOUNCE_SECONDS).timeout
	if request_id != _resource_search_request_id or not is_instance_valid(_resource_search):
		return
	_populate_resource_grid()

func _set_resource_search_text(value: String) -> void:
	if _resource_search == null or _resource_search.text == value:
		return
	# 程序化清空也必须让尚未到期的搜索 debounce 失效，避免旧请求重建新目录。
	_resource_search_request_id += 1
	_resource_search_signal_suppressed = true
	_resource_search.text = value
	_resource_search_signal_suppressed = false

func _update_resource_tab_visuals() -> void:
	for key_any in _resource_tab_buttons.keys():
		var key := str(key_any)
		var button := _resource_tab_buttons[key] as Button
		if button:
			button.set_pressed_no_signal(key == _active_resource_tab)
			button.add_theme_color_override("font_color", COLOR_TEXT if key == _active_resource_tab else COLOR_TEXT_MUTED)
	if _resource_header_add_button:
		_resource_header_add_button.tooltip_text = "添加" + _resource_kind_name(_active_resource_tab)

func _on_resource_header_add_pressed() -> void:
	_on_add_asset_requested(_active_resource_tab)

func _populate_resource_grid() -> void:
	if _resource_grid == null:
		return
	_cancel_background_view_requests()
	_music_preview_buttons_by_path.clear()
	_clear_beta_children(_resource_grid)
	var entries: Array = _character_entries
	_resource_grid.columns = 3
	_resource_grid.add_theme_constant_override("h_separation", 4)
	_resource_grid.add_theme_constant_override("v_separation", 4)
	if _active_resource_tab == "background":
		_resource_grid.columns = 3
	elif _active_resource_tab == "music":
		entries = _music_entries
		_resource_grid.columns = 1
		_resource_grid.add_theme_constant_override("h_separation", 0)
		_resource_grid.add_theme_constant_override("v_separation", 0)

	var query := _resource_search.text.strip_edges().to_lower() if _resource_search else ""
	if _active_resource_tab == "background":
		_populate_background_folder_groups(query)
		if _resource_scroll:
			_resource_scroll.scroll_vertical = 0
		return
	var visible_count := 0
	for entry_any in entries:
		if typeof(entry_any) != TYPE_DICTIONARY:
			continue
		var entry := entry_any as Dictionary
		var display_name := str(entry.get("display", ""))
		var key := str(entry.get("key", ""))
		if not query.is_empty() and display_name.to_lower().find(query) == -1:
			continue
		var texture: Texture2D = null
		if _active_resource_tab == "character":
			texture = _get_character_thumbnail(key)
		elif _active_resource_tab == "background":
			texture = _get_background_thumbnail(key)
		if _active_resource_tab == "music":
			_resource_grid.add_child(_make_music_resource_row(display_name, key))
		else:
			_resource_grid.add_child(_make_resource_card(display_name, key, _active_resource_tab, texture))
		visible_count += 1
		if visible_count >= MAX_VISIBLE_RESOURCES:
			break
	if _active_resource_tab == "music":
		_update_music_preview_buttons()
	if _resource_scroll:
		_resource_scroll.scroll_vertical = 0

func _populate_background_folder_groups(query: String) -> void:
	var groups: Dictionary = {}
	for entry_any in _background_entries:
		if typeof(entry_any) != TYPE_DICTIONARY:
			continue
		var entry := entry_any as Dictionary
		var folder := str(entry.get("folder", "根目录"))
		if not groups.has(folder):
			groups[folder] = []
		(groups[folder] as Array).append(entry)

	var folders: Array[String] = []
	for folder_any in groups.keys():
		folders.append(str(folder_any))
	folders.sort()
	if folders.has("根目录"):
		folders.erase("根目录")
		folders.push_front("根目录")
	if folders.has("自定义"):
		folders.erase("自定义")
		folders.append("自定义")
	if folders.is_empty():
		_expanded_background_folder = ""
		return
	if not _expanded_background_folder.is_empty() and not groups.has(_expanded_background_folder):
		_expanded_background_folder = ""

	if not query.is_empty():
		var matching_entries: Array = []
		for folder in folders:
			var folder_entries := groups.get(folder, []) as Array
			var folder_matches := folder.to_lower().find(query) != -1
			if folder_matches:
				_resource_grid.add_child(_make_background_folder_tile(folder, folder_entries))
			for entry_any in folder_entries:
				var entry := entry_any as Dictionary
				var display_name := str(entry.get("display", ""))
				var key := str(entry.get("key", ""))
				var file_name := key.get_file().get_basename().to_lower()
				if display_name.to_lower().find(query) == -1 and file_name.find(query) == -1:
					continue
				matching_entries.append(entry)
		_set_background_page_entries(matching_entries)
		return

	if _expanded_background_folder.is_empty():
		for folder in folders:
			_resource_grid.add_child(_make_background_folder_tile(folder, groups.get(folder, []) as Array))
		return

	_resource_grid.add_child(_make_background_back_tile())
	_set_background_page_entries(groups.get(_expanded_background_folder, []) as Array)

func _set_background_page_entries(entries: Array) -> void:
	_background_page_entries = entries.duplicate()
	_background_page_loaded = 0
	_append_background_page()
	_ensure_background_page_fills_view(_background_view_generation)

func _append_background_page() -> void:
	if _background_page_append_pending or _active_resource_tab != "background":
		return
	if _background_page_loaded >= _background_page_entries.size():
		return
	_background_page_append_pending = true
	var page_end := mini(_background_page_loaded + BACKGROUND_PAGE_SIZE, _background_page_entries.size())
	for index in range(_background_page_loaded, page_end):
		var entry := _background_page_entries[index] as Dictionary
		var display_name := str(entry.get("display", ""))
		var key := str(entry.get("key", ""))
		var cached := _get_cached_background_thumbnail(key)
		var card := _make_resource_card(display_name, key, "background", cached)
		_resource_grid.add_child(card)
		if cached == null:
			_queue_background_thumbnail(key, card)
	_background_page_loaded = page_end
	_background_page_append_pending = false

func _ensure_background_page_fills_view(generation: int) -> void:
	await get_tree().process_frame
	if generation != _background_view_generation or _active_resource_tab != "background":
		return
	if _background_page_loaded >= _background_page_entries.size() or not is_instance_valid(_resource_scroll):
		return
	var scroll_bar := _resource_scroll.get_v_scroll_bar()
	if scroll_bar != null and scroll_bar.max_value <= scroll_bar.page + 1.0:
		_append_background_page()
		_ensure_background_page_fills_view(generation)

func _on_resource_scroll_changed(value: float) -> void:
	if _active_resource_tab != "background" or _background_page_loaded >= _background_page_entries.size():
		return
	var scroll_bar := _resource_scroll.get_v_scroll_bar()
	if scroll_bar == null:
		return
	if value + scroll_bar.page >= scroll_bar.max_value - 140.0:
		_schedule_background_page_append()

func _schedule_background_page_append() -> void:
	var generation := _background_view_generation
	if _background_page_append_request_generation == generation:
		return
	_background_page_append_request_generation = generation
	call_deferred("_append_background_page_deferred", generation)

func _append_background_page_deferred(expected_generation: int) -> void:
	if expected_generation != _background_view_generation:
		return
	if _background_page_append_request_generation != expected_generation:
		return
	_background_page_append_request_generation = -1
	_append_background_page()

func _make_background_folder_tile(folder: String, entries: Array) -> Control:
	var tile := _make_background_navigation_tile(folder, "%s（%d 项）" % [folder, entries.size()], [], false)
	var glyph_any: Variant = tile.get_meta("folder_glyph", null)
	if glyph_any is FolderTileGlyph:
		var glyph := glyph_any as FolderTileGlyph
		for index in range(mini(entries.size(), 4)):
			var entry := entries[index] as Dictionary
			_queue_background_thumbnail(str(entry.get("key", "")), glyph, index)
	return tile

func _make_background_back_tile() -> Control:
	return _make_background_navigation_tile("返回", "返回背景文件夹", [], true)

func _make_background_navigation_tile(label_text: String, tooltip_text: String, previews: Array, back_tile: bool) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(74, 92)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var folder_style := _make_style(COLOR_INPUT, COLOR_LINE, 4)
	folder_style.content_margin_left = 2
	folder_style.content_margin_top = 2
	folder_style.content_margin_right = 2
	folder_style.content_margin_bottom = 2
	panel.add_theme_stylebox_override("panel", folder_style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	panel.add_child(column)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(72, 66)
	column.add_child(holder)
	var glyph := FolderTileGlyph.new()
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.configure(previews, back_tile)
	holder.add_child(glyph)
	panel.set_meta("folder_glyph", glyph)
	var label := Label.new()
	label.custom_minimum_size = Vector2(72, 18)
	label.text = label_text
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", COLOR_TEXT)
	label.add_theme_font_size_override("font_size", 11)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(label)
	var button := Button.new()
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.text = ""
	button.tooltip_text = tooltip_text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _make_style(Color.TRANSPARENT, Color.TRANSPARENT, 4))
	button.add_theme_stylebox_override("hover", _make_style(Color(0.28, 0.72, 0.83, 0.07), COLOR_CYAN, 4))
	button.add_theme_stylebox_override("pressed", _make_style(Color(0.28, 0.72, 0.83, 0.12), COLOR_CYAN, 4))
	button.pressed.connect(_on_background_folder_pressed.bind("" if back_tile else label_text))
	panel.add_child(button)
	return panel

func _make_background_search_limit_hint() -> Control:
	var hint := Label.new()
	hint.custom_minimum_size = Vector2(74, 46)
	hint.text = "结果较多\n请缩小范围"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	hint.add_theme_font_size_override("font_size", 11)
	return hint

func _cancel_background_view_requests() -> void:
	_background_view_generation += 1
	_background_page_entries.clear()
	_background_page_loaded = 0
	_background_page_append_pending = false
	_background_page_append_request_generation = -1
	_background_thumbnail_pending_paths.clear()
	_background_thumbnail_queued.clear()
	_background_thumbnail_targets.clear()

func _queue_background_thumbnail(path: String, target: Control, folder_slot: int = -1) -> void:
	if path.is_empty() or target == null or not is_instance_valid(target):
		return
	var target_data := {
		"generation": _background_view_generation,
		"target": weakref(target),
		"kind": "folder" if target is FolderTileGlyph else "card",
		"slot": folder_slot,
	}
	var cached := _get_cached_background_thumbnail(path)
	if cached != null:
		_apply_background_thumbnail_target(path, cached, target_data, false)
		return
	if not _background_thumbnail_targets.has(path):
		_background_thumbnail_targets[path] = []
	(_background_thumbnail_targets[path] as Array).append(target_data)
	if _background_thumbnail_active.has(path) or _background_thumbnail_queued.has(path):
		return
	_background_thumbnail_queued[path] = true
	_background_thumbnail_pending_paths.append(path)

func _process_background_thumbnail_queue() -> bool:
	var finalized := false
	var finalized_count := 0
	for path_any in _background_thumbnail_active.keys().duplicate():
		if finalized_count >= BACKGROUND_THUMBNAIL_FINALIZE_PER_FRAME:
			break
		var path := str(path_any)
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var texture := ResourceLoader.load_threaded_get(path) as Texture2D
			var thumbnail := _get_texture_thumbnail_fit(texture, BACKGROUND_THUMBNAIL_SIZE) if texture != null else null
			_background_thumbnail_active.erase(path)
			_complete_background_thumbnail(path, thumbnail, thumbnail != null)
			finalized = true
			finalized_count += 1
		elif status == ResourceLoader.THREAD_LOAD_FAILED:
			_background_thumbnail_active.erase(path)
			_complete_background_thumbnail(path, null, false)
		elif status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_background_thumbnail_active.erase(path)
			var retry_count := int(_background_thumbnail_retry_counts.get(path, 0))
			if _background_thumbnail_targets.has(path) and retry_count < 1:
				_background_thumbnail_retry_counts[path] = retry_count + 1
				_background_thumbnail_queued[path] = true
				_background_thumbnail_pending_paths.push_front(path)
			else:
				_complete_background_thumbnail(path, null, false)

	var starts := 0
	while starts < BACKGROUND_THUMBNAIL_STARTS_PER_FRAME \
		and _background_thumbnail_active.size() < BACKGROUND_THUMBNAIL_MAX_ACTIVE_LOADS \
		and not _background_thumbnail_pending_paths.is_empty():
		var path: String = _background_thumbnail_pending_paths.pop_front()
		_background_thumbnail_queued.erase(path)
		var cached := _get_cached_background_thumbnail(path)
		if cached != null:
			_complete_background_thumbnail(path, cached, false)
			starts += 1
			continue
		var disk_thumbnail := _load_persistent_background_thumbnail(path)
		if disk_thumbnail != null:
			_store_background_thumbnail(path, disk_thumbnail)
			_complete_background_thumbnail(path, disk_thumbnail, false)
			finalized = true
			starts += 1
			continue
		if path.begins_with("res://") and ResourceLoader.exists(path):
			if _adopt_background_threaded_load(path):
				_background_thumbnail_active[path] = true
			else:
				var request_error := ResourceLoader.load_threaded_request(path, "Texture2D", false, ResourceLoader.CACHE_MODE_REUSE)
				if request_error == OK:
					_background_thumbnail_active[path] = true
				elif request_error == ERR_BUSY:
					# 其他消费者仍持有同一路径时留到下一帧重试，不争抢其 token。
					_background_thumbnail_queued[path] = true
					_background_thumbnail_pending_paths.push_front(path)
					break
				else:
					# 失败时保持占位图；绝不在点击后的主线程回退为同步整图加载。
					_complete_background_thumbnail(path, null, false)
		else:
			var thumbnail := _load_custom_background_thumbnail(path)
			_complete_background_thumbnail(path, thumbnail, thumbnail != null)
			finalized = true
			# 玩家自定义图目前按帧串行处理，至少避免一帧同时解码多张大图。
			starts += 1
			break
		starts += 1
	return finalized

func _complete_background_thumbnail(path: String, texture: Texture2D, persist: bool) -> void:
	_background_thumbnail_retry_counts.erase(path)
	if texture != null:
		_store_background_thumbnail(path, texture)
		if persist:
			_queue_background_thumbnail_persist(path, texture)
	var targets := _background_thumbnail_targets.get(path, []) as Array
	_background_thumbnail_targets.erase(path)
	if texture == null:
		return
	for target_any in targets:
		_apply_background_thumbnail_target(path, texture, target_any as Dictionary, true)

func _adopt_background_threaded_load(path: String) -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	for node_any in tree.get_nodes_in_group(BACKGROUND_THUMBNAIL_DRAINER_GROUP):
		if node_any is BackgroundThreadedLoadDrainer and (node_any as BackgroundThreadedLoadDrainer).release_path(path):
			return true
	return false

func _apply_background_thumbnail_target(path: String, texture: Texture2D, target_data: Dictionary, animate: bool) -> void:
	if int(target_data.get("generation", -1)) != _background_view_generation or _active_resource_tab != "background":
		return
	var target_ref := target_data.get("target", null) as WeakRef
	if target_ref == null:
		return
	var target := target_ref.get_ref() as Control
	if target == null or not is_instance_valid(target):
		return
	if str(target_data.get("kind", "")) == "folder" and target is FolderTileGlyph:
		(target as FolderTileGlyph).set_preview(int(target_data.get("slot", -1)), texture)
		return
	var button_any: Variant = target.get_meta("thumbnail_button", null)
	if not (button_any is TextureButton):
		return
	var button := button_any as TextureButton
	if str(button.get_meta("background_key", "")) != path:
		return
	button.texture_normal = texture
	var placeholder_any: Variant = target.get_meta("thumbnail_placeholder", null)
	if placeholder_any is Control:
		(placeholder_any as Control).visible = false
	if animate:
		button.modulate.a = 0.15
		button.create_tween().tween_property(button, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _load_custom_background_thumbnail(path: String) -> Texture2D:
	var raw_path := path.trim_suffix(".remap")
	var absolute_path := ProjectSettings.globalize_path(raw_path) if raw_path.begins_with("user://") else raw_path
	var image := Image.new()
	if image.load(absolute_path) != OK or image.is_empty():
		return null
	return _create_background_thumbnail_from_image(image)

func _create_background_thumbnail_from_image(source_image: Image) -> Texture2D:
	if source_image == null or source_image.is_empty():
		return null
	var source_size := source_image.get_size()
	if source_size.x <= 0 or source_size.y <= 0:
		return null
	var scale_factor := minf(
		float(BACKGROUND_THUMBNAIL_SIZE.x) / float(source_size.x),
		float(BACKGROUND_THUMBNAIL_SIZE.y) / float(source_size.y)
	)
	var scaled_size := Vector2i(
		maxi(1, int(round(float(source_size.x) * scale_factor))),
		maxi(1, int(round(float(source_size.y) * scale_factor)))
	)
	var scaled := source_image.duplicate()
	if scaled.get_format() != Image.FORMAT_RGBA8:
		scaled.convert(Image.FORMAT_RGBA8)
	scaled.resize(scaled_size.x, scaled_size.y, Image.INTERPOLATE_BILINEAR)
	var canvas := Image.create(BACKGROUND_THUMBNAIL_SIZE.x, BACKGROUND_THUMBNAIL_SIZE.y, false, Image.FORMAT_RGBA8)
	canvas.fill(Color.TRANSPARENT)
	canvas.blit_rect(
		scaled,
		Rect2i(Vector2i.ZERO, scaled_size),
		Vector2i(
			int(float(BACKGROUND_THUMBNAIL_SIZE.x - scaled_size.x) / 2.0),
			int(float(BACKGROUND_THUMBNAIL_SIZE.y - scaled_size.y) / 2.0)
		)
	)
	return ImageTexture.create_from_image(canvas)

func _get_cached_background_thumbnail(source_path: String) -> Texture2D:
	if not _background_thumbnail_cache.has(source_path):
		return null
	var texture := _background_thumbnail_cache.get(source_path, null) as Texture2D
	if texture == null:
		_background_thumbnail_cache.erase(source_path)
		_background_thumbnail_signatures.erase(source_path)
		_background_thumbnail_lru.erase(source_path)
		return null
	var stored_signature := str(_background_thumbnail_signatures.get(source_path, ""))
	# 内置 res:// 资源在同一个编辑器实例中不会被玩家覆盖，避免每张卡重复访问磁盘。
	# 自定义资源则每次核验 mtime/size，覆盖同一路径后不会继续使用旧缩略图。
	if stored_signature.is_empty() or (not source_path.begins_with("res://") and stored_signature != _background_thumbnail_source_signature(source_path)):
		_background_thumbnail_cache.erase(source_path)
		_background_thumbnail_signatures.erase(source_path)
		_background_thumbnail_lru.erase(source_path)
		return null
	_touch_background_thumbnail_lru(source_path)
	return texture

func _store_background_thumbnail(source_path: String, texture: Texture2D) -> void:
	if texture == null:
		return
	_background_thumbnail_cache[source_path] = texture
	_background_thumbnail_signatures[source_path] = _background_thumbnail_source_signature(source_path)
	_touch_background_thumbnail_lru(source_path)
	while _background_thumbnail_lru.size() > BACKGROUND_THUMBNAIL_MEMORY_LIMIT:
		var evicted_path: String = _background_thumbnail_lru.pop_front()
		_background_thumbnail_cache.erase(evicted_path)
		_background_thumbnail_signatures.erase(evicted_path)

func _touch_background_thumbnail_lru(source_path: String) -> void:
	_background_thumbnail_lru.erase(source_path)
	_background_thumbnail_lru.append(source_path)

func _background_thumbnail_source_signature(source_path: String) -> String:
	var raw_path := source_path.trim_suffix(".remap")
	var modified_time := FileAccess.get_modified_time(raw_path)
	var source_size := 0
	var source_file := FileAccess.open(raw_path, FileAccess.READ)
	if source_file != null:
		source_size = source_file.get_length()
	var asset_revision := BACKGROUND_THUMBNAIL_ASSET_REVISION if raw_path.begins_with("res://") else "custom"
	return "%s|%s|%s|%d|%d|%dx%d" % [
		BACKGROUND_THUMBNAIL_CACHE_SCHEMA,
		asset_revision,
		raw_path.replace("\\", "/"),
		modified_time,
		source_size,
		BACKGROUND_THUMBNAIL_SIZE.x,
		BACKGROUND_THUMBNAIL_SIZE.y,
	]

func _background_thumbnail_cache_path(source_path: String) -> String:
	return BACKGROUND_THUMBNAIL_CACHE_DIR + "/" + _background_thumbnail_source_signature(source_path).sha256_text() + ".webp"

func _load_persistent_background_thumbnail(source_path: String) -> Texture2D:
	var cache_path := _background_thumbnail_cache_path(source_path)
	if not FileAccess.file_exists(cache_path):
		return null
	var image := Image.new()
	var absolute_path := ProjectSettings.globalize_path(cache_path)
	if image.load(absolute_path) != OK or image.is_empty() or image.get_size() != BACKGROUND_THUMBNAIL_SIZE:
		DirAccess.remove_absolute(absolute_path)
		return null
	return ImageTexture.create_from_image(image)

func _queue_background_thumbnail_persist(source_path: String, texture: Texture2D) -> void:
	var cache_path := _background_thumbnail_cache_path(source_path)
	if FileAccess.file_exists(cache_path) or _background_thumbnail_persist_queued.has(cache_path):
		return
	if _background_thumbnail_persist_queue.size() >= BACKGROUND_THUMBNAIL_PERSIST_QUEUE_LIMIT:
		return
	_background_thumbnail_persist_queued[cache_path] = true
	_background_thumbnail_persist_queue.append({
		"cache_path": cache_path,
		"texture": texture,
	})

func _process_background_thumbnail_persist_queue() -> void:
	if _background_thumbnail_persist_queue.is_empty():
		return
	var job := _background_thumbnail_persist_queue.pop_front() as Dictionary
	var cache_path := str(job.get("cache_path", ""))
	_background_thumbnail_persist_queued.erase(cache_path)
	var texture := job.get("texture", null) as Texture2D
	if cache_path.is_empty() or texture == null or FileAccess.file_exists(cache_path):
		return
	var absolute_directory := ProjectSettings.globalize_path(BACKGROUND_THUMBNAIL_CACHE_DIR)
	if DirAccess.make_dir_recursive_absolute(absolute_directory) != OK:
		return
	var image := texture.get_image()
	if image != null and not image.is_empty():
		var _save_error := image.save_webp(ProjectSettings.globalize_path(cache_path), false, 0.82)

func _run_background_thumbnail_cache_maintenance() -> void:
	_background_cache_maintenance_done = true
	var absolute_directory := ProjectSettings.globalize_path(BACKGROUND_THUMBNAIL_CACHE_DIR)
	if not DirAccess.dir_exists_absolute(absolute_directory):
		return
	var files: Array[Dictionary] = []
	var total_bytes := 0
	for file_name in DirAccess.get_files_at(BACKGROUND_THUMBNAIL_CACHE_DIR):
		if not file_name.to_lower().ends_with(".webp"):
			continue
		var cache_path := BACKGROUND_THUMBNAIL_CACHE_DIR + "/" + file_name
		var cache_file := FileAccess.open(cache_path, FileAccess.READ)
		var file_size := cache_file.get_length() if cache_file != null else 0
		total_bytes += file_size
		files.append({
			"path": ProjectSettings.globalize_path(cache_path),
			"size": file_size,
			"mtime": FileAccess.get_modified_time(cache_path),
		})
	files.sort_custom(_background_cache_file_is_older)
	var remove_count := maxi(0, files.size() - BACKGROUND_THUMBNAIL_DISK_FILE_LIMIT)
	var index := 0
	while index < files.size() and (index < remove_count or total_bytes > BACKGROUND_THUMBNAIL_DISK_BYTE_LIMIT):
		var entry := files[index]
		var absolute_path := str(entry.get("path", ""))
		var file_size := int(entry.get("size", 0))
		if not absolute_path.is_empty() and DirAccess.remove_absolute(absolute_path) == OK:
			total_bytes -= file_size
		index += 1

func _background_cache_file_is_older(a: Dictionary, b: Dictionary) -> bool:
	return int(a.get("mtime", 0)) < int(b.get("mtime", 0))

func _on_background_folder_pressed(folder: String) -> void:
	if Time.get_ticks_msec() < _resource_click_suppressed_until_msec:
		return
	if _expanded_background_folder == folder:
		if _resource_search and not _resource_search.text.is_empty():
			_set_resource_search_text("")
			_populate_resource_grid()
		return
	_reset_resource_pointer_gesture()
	if _expanded_background_folder.is_empty() and not folder.is_empty() and _resource_scroll:
		_background_root_scroll = _resource_scroll.scroll_vertical
	_expanded_background_folder = folder
	if _resource_search and not _resource_search.text.is_empty():
		_set_resource_search_text("")
	_populate_resource_grid()
	_restore_resource_scroll_after_layout(
		_background_root_scroll if folder.is_empty() else 0,
		_background_view_generation,
		folder
	)

func _restore_resource_scroll_after_layout(value: int, generation: int, expected_folder: String) -> void:
	await get_tree().process_frame
	if generation != _background_view_generation \
		or _active_resource_tab != "background" \
		or _expanded_background_folder != expected_folder:
		return
	if _resource_scroll:
		_resource_scroll.scroll_vertical = value

func _make_resource_card(display_name: String, key: String, kind: String, texture: Texture2D) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(74, 92 if kind != "music" else 48)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card_style := _make_style(COLOR_INPUT, COLOR_LINE, 4)
	card_style.content_margin_left = 2
	card_style.content_margin_top = 2
	card_style.content_margin_right = 2
	card_style.content_margin_bottom = 2
	panel.add_theme_stylebox_override("panel", card_style)
	_configure_resource_drag_source(panel, kind, key, display_name)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	panel.add_child(column)

	var holder := Control.new()
	holder.custom_minimum_size = Vector2(72, 66 if kind != "music" else 22)
	column.add_child(holder)
	var select_button := TextureButton.new()
	select_button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	select_button.ignore_texture_size = true
	select_button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	select_button.texture_normal = texture
	select_button.set_meta("background_key", key if kind == "background" else "")
	select_button.tooltip_text = "%s\n拖动到%s轨道" % [display_name, "角色" if kind in ["character", "expression"] else _resource_kind_name(kind)]
	select_button.pressed.connect(_on_resource_selected.bind(kind, key))
	_configure_resource_drag_source(select_button, kind, key, display_name)
	holder.add_child(select_button)
	panel.set_meta("thumbnail_button", select_button)
	if texture == null:
		var placeholder := Label.new()
		placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		placeholder.text = "MUSIC" if kind == "music" else display_name.substr(0, 2).to_upper()
		placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		placeholder.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
		placeholder.add_theme_font_size_override("font_size", 11)
		placeholder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(placeholder)
		panel.set_meta("thumbnail_placeholder", placeholder)

	var label_holder := Control.new()
	label_holder.custom_minimum_size = Vector2(72, 18)
	label_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(label_holder)
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.text = display_name
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.tooltip_text = display_name
	label.add_theme_color_override("font_color", COLOR_TEXT)
	label.add_theme_font_size_override("font_size", 11)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label_holder.add_child(label)
	return panel

func _make_music_resource_row(display_name: String, key: String) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, 40)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row_style := StyleBoxFlat.new()
	row_style.bg_color = COLOR_INPUT
	row_style.border_width_bottom = 1
	row_style.border_color = COLOR_LINE
	row_style.content_margin_left = 4
	row_style.content_margin_top = 2
	row_style.content_margin_right = 4
	row_style.content_margin_bottom = 2
	panel.add_theme_stylebox_override("panel", row_style)
	_configure_resource_drag_source(panel, "music", key, display_name)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 4)
	panel.add_child(row)

	var drag_button := Button.new()
	drag_button.text = display_name
	drag_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	drag_button.clip_text = true
	drag_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	drag_button.tooltip_text = "%s\n拖动到音乐轨道" % display_name
	drag_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drag_button.custom_minimum_size = Vector2(0, 34)
	_configure_flat_button(drag_button)
	_configure_resource_drag_source(drag_button, "music", key, display_name)
	row.add_child(drag_button)

	var preview_button := Button.new()
	preview_button.text = ""
	preview_button.tooltip_text = "试听音乐"
	preview_button.custom_minimum_size = Vector2(32, 32)
	preview_button.focus_mode = Control.FOCUS_NONE
	preview_button.add_theme_stylebox_override("normal", _make_style(Color.TRANSPARENT, Color.TRANSPARENT, 3))
	preview_button.add_theme_stylebox_override("hover", _make_style(Color(0.28, 0.72, 0.83, 0.08), Color.TRANSPARENT, 3))
	preview_button.add_theme_stylebox_override("pressed", _make_style(Color(0.28, 0.72, 0.83, 0.14), Color.TRANSPARENT, 3))
	var preview_glyph := MusicPreviewGlyph.new()
	preview_glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_button.add_child(preview_glyph)
	preview_button.set_meta("preview_glyph", preview_glyph)
	preview_button.pressed.connect(_toggle_test_music_preview.bind(key))
	row.add_child(preview_button)
	_music_preview_buttons_by_path[key] = preview_button
	return panel

func _toggle_test_music_preview(full_path: String) -> void:
	if Time.get_ticks_msec() < _resource_click_suppressed_until_msec:
		return
	_ensure_music_preview_player()
	if _music_preview_player == null:
		return
	if _music_preview_current_path != full_path:
		_music_preview_player.stop()
		_music_preview_player.stream_paused = false
		var stream := _load_audio_stream_any(full_path)
		if stream == null:
			_music_preview_current_path = ""
			_update_music_preview_buttons()
			_show_notice("无法加载音乐资源：\n" + full_path)
			return
		_music_preview_player.stream = stream
		_music_preview_player.play()
		_music_preview_current_path = full_path
	else:
		if _music_preview_player.playing:
			_music_preview_player.stream_paused = not _music_preview_player.stream_paused
		else:
			_music_preview_player.stream_paused = false
			_music_preview_player.play()
	_update_music_preview_buttons()

func _update_music_preview_buttons() -> void:
	for key_any in _music_preview_buttons_by_path.keys():
		var path := str(key_any)
		var raw_button: Variant = _music_preview_buttons_by_path.get(path)
		if raw_button == null or not is_instance_valid(raw_button):
			_music_preview_buttons_by_path.erase(path)
			continue
		var button := raw_button as Button
		if button == null:
			_music_preview_buttons_by_path.erase(path)
			continue

		var is_current := path == _music_preview_current_path
		var is_playing := _music_preview_player != null and is_current and _music_preview_player.playing
		var is_paused := is_playing and _music_preview_player.stream_paused
		button.text = ""
		button.tooltip_text = "暂停试听" if is_playing and not is_paused else ("继续试听" if is_paused else "试听音乐")
		var glyph_any: Variant = button.get_meta("preview_glyph", null)
		if glyph_any is MusicPreviewGlyph:
			var glyph := glyph_any as MusicPreviewGlyph
			glyph.set_visual_state(
				MusicPreviewGlyph.STATE_PAUSE if is_playing and not is_paused
				else (MusicPreviewGlyph.STATE_RESUME if is_paused else MusicPreviewGlyph.STATE_PLAY)
			)

func _configure_resource_drag_source(control: Control, kind: String, key: String, display_name: String) -> void:
	var character_key := _selected_resource_character if kind == "expression" else ""
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	control.set_drag_forwarding(
		Callable(self, "_get_drag_data_for_resource").bind(control, kind, key, display_name, character_key),
		Callable(self, "_can_drop_data_on_resource"),
		Callable(self, "_drop_data_on_resource")
	)

func _get_drag_data_for_resource(_at_position: Vector2, source_control: Control, kind: String, key: String, display_name: String, character_key: String) -> Variant:
	if is_previewing or key.is_empty() or _resource_pointer_mode == ResourcePointerMode.PANNING:
		return null
	_resource_pointer_mode = ResourcePointerMode.RESOURCE_DRAG
	var preview := _make_timeline_drag_preview(display_name)
	source_control.set_drag_preview(preview)
	return {
		"drag_type": "beta_editor_resource",
		"kind": kind,
		"key": key,
		"display": display_name,
		"character_key": character_key,
	}

func _make_timeline_drag_preview(display_name: String) -> Control:
	# 固定外框避免内部卡片在形变时改变原生拖拽预览的鼠标锚点。
	var preview := Control.new()
	preview.custom_minimum_size = Vector2(112, 56)
	preview.size = Vector2(112, 56)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var chip := PanelContainer.new()
	chip.position = Vector2(14, 11)
	chip.size = Vector2(84, 34)
	chip.pivot_offset = chip.size * 0.5
	chip.scale = Vector2(0.72, 0.72)
	chip.modulate.a = 0.45
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", _make_style(COLOR_SURFACE_ALT, COLOR_LINE_STRONG, 3))
	preview.add_child(chip)

	var label := Label.new()
	label.text = display_name
	label.clip_text = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", COLOR_TEXT)
	label.add_theme_font_size_override("font_size", 12)
	chip.add_child(label)

	preview.set_meta("timeline_chip", chip)
	_active_timeline_drag_preview = preview
	preview.tree_entered.connect(_animate_timeline_drag_preview.bind(preview), CONNECT_ONE_SHOT)
	return preview

func _animate_timeline_drag_preview(preview: Control) -> void:
	await get_tree().process_frame
	if not is_instance_valid(preview):
		return
	var chip := preview.get_meta("timeline_chip", null) as Control
	if chip == null or not is_instance_valid(chip):
		return
	var tween := preview.create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(chip, "scale", Vector2.ONE, 0.17)
	tween.tween_property(chip, "modulate:a", 1.0, 0.14)

func _set_timeline_drag_preview_accepted(accepted: bool) -> void:
	if _active_timeline_drag_preview == null or not is_instance_valid(_active_timeline_drag_preview):
		return
	var chip := _active_timeline_drag_preview.get_meta("timeline_chip", null) as PanelContainer
	if chip == null or not is_instance_valid(chip):
		return
	var border := COLOR_CYAN if accepted else COLOR_LINE_STRONG
	var background := Color("11212a") if accepted else COLOR_SURFACE_ALT
	chip.add_theme_stylebox_override("panel", _make_style(background, border, 3))

func _can_drop_data_on_resource(_at_position: Vector2, _data: Variant) -> bool:
	_clear_timeline_drop_target()
	return false

func _drop_data_on_resource(_at_position: Vector2, _data: Variant) -> void:
	_clear_timeline_drop_target()

func _on_resource_selected(kind: String, key: String) -> void:
	if Time.get_ticks_msec() < _resource_click_suppressed_until_msec:
		return
	if kind == "character":
		_selected_resource_character = key
		_refresh_expression_area()

func _refresh_expression_area() -> void:
	var should_show := _active_resource_tab == "character"
	_set_expression_area_visible(should_show)
	if not should_show:
		return
	if _selected_resource_character.is_empty():
		_clear_beta_children(_expression_grid)
		_expression_header.text = "表情"
		_expression_empty_label.visible = true
		_expression_empty_label.text = "选择上方角色后显示对应表情"
		return
	_populate_expression_grid(_selected_resource_character)

func _populate_expression_grid(character_key: String) -> void:
	_clear_beta_children(_expression_grid)
	if _expression_scroll:
		_expression_scroll.scroll_vertical = 0
	var expressions := _get_character_expressions(character_key)
	_expression_header.text = character_key.get_file().get_basename() + " · 表情"
	if _expression_empty_label:
		_expression_empty_label.visible = expressions.is_empty()
		_expression_empty_label.text = "该角色暂无可用表情" if expressions.is_empty() else ""
	var count := 0
	for expression_name in expressions:
		var texture := _get_expression_thumbnail(character_key, expression_name)
		_expression_grid.add_child(_make_resource_card(expression_name, expression_name, "expression", texture))
		count += 1
		if count >= 18:
			break

func _set_expression_area_visible(visible_flag: bool) -> void:
	if _expression_separator:
		_expression_separator.visible = visible_flag
	if _expression_header:
		_expression_header.visible = visible_flag
	if _expression_view:
		_expression_view.visible = visible_flag

func _on_add_asset_requested(kind: String) -> void:
	_notice_dialog.dialog_text = "%s素材请从工程管理器的“导入自定义素材”进入。\n这里的按钮先保留为新版资源栏入口。" % _resource_kind_name(kind)
	_notice_dialog.popup_centered(Vector2i(500, 190))

func _resource_kind_name(kind: String) -> String:
	match kind:
		"character": return "角色"
		"expression": return "表情"
		"background": return "背景"
		"music": return "音乐"
	return "资源"

func _append_test_block(block_type: int, params: Dictionary, history_text: String) -> void:
	_insert_test_block(block_type, params, history_text, script_blocks.size())

func _insert_test_block(block_type: int, params: Dictionary, history_text: String, insert_index: int) -> void:
	_insert_test_block_animated(block_type, params, history_text, insert_index, Vector2.ZERO, false)

func _insert_test_block_animated(block_type: int, params: Dictionary, history_text: String, insert_index: int, landing_position: Vector2, from_drag: bool) -> void:
	_commit_active_property_editor()
	insert_index = clampi(insert_index, 0, script_blocks.size())
	var previous_positions := _capture_timeline_card_positions()
	var block := ScriptBlock.new(block_type)
	block.params = params.duplicate(true)
	script_blocks.insert(insert_index, block)
	_create_simplified_block_ui(block, false)
	if is_instance_valid(block.ui_node) and block.ui_node.get_parent() == script_sequence:
		script_sequence.move_child(block.ui_node, mini(insert_index, script_sequence.get_child_count() - 1))
	_refresh_all_block_numbers()
	_save_project()
	_validate_all_blocks()
	_save_state_label.text = "已保存"
	_add_history(history_text)
	_rebuild_timeline()
	_refresh_validation_badge()
	_select_test_block(insert_index)
	_animate_timeline_relayout(previous_positions, block, landing_position, from_drag)

func _bind_timeline_drop_target(control: Control, source_block: ScriptBlock = null) -> void:
	if source_block != null:
		control.set_meta("timeline_block", source_block)
	control.set_drag_forwarding(
		Callable(self, "_get_timeline_drag_data").bind(control, source_block),
		Callable(self, "_can_drop_resource_on_timeline").bind(control),
		Callable(self, "_drop_resource_on_timeline").bind(control)
	)

func _get_timeline_drag_data(_at_position: Vector2, source_control: Control, source_block: ScriptBlock) -> Variant:
	if is_previewing or _timeline_trim_active or source_block == null or not script_blocks.has(source_block):
		return null
	_timeline_click_suppressed_until_msec = Time.get_ticks_msec() + 180
	_timeline_drag_in_progress = true
	var preview := _make_timeline_drag_preview(_timeline_card_text(script_blocks.find(source_block), source_block))
	source_control.set_drag_preview(preview)
	return {
		"drag_type": "beta_editor_block",
		"block": source_block,
	}

func _can_drop_resource_on_timeline(at_position: Vector2, data: Variant, target_control: Control) -> bool:
	if is_previewing or typeof(data) != TYPE_DICTIONARY:
		_clear_timeline_drop_target()
		return false
	var payload := data as Dictionary
	var drag_type := str(payload.get("drag_type", ""))
	if drag_type == "beta_editor_block":
		return _can_drop_timeline_block(at_position, payload, target_control)
	if drag_type != "beta_editor_resource" or str(payload.get("key", "")).is_empty():
		_clear_timeline_drop_target()
		return false
	var local_position := _timeline_local_position(target_control, at_position)
	var row := _timeline_row_at_y(local_position.y)
	var target_step := _timeline_step_at_x(local_position.x)
	var insert_index := _timeline_script_insert_index_for_step(target_step, script_blocks)
	var kind := str(payload.get("kind", ""))
	var accepts_kind := (
		(kind == "character" and row in [1, 2])
		or (kind == "expression" and row in [1, 2])
		or (kind == "background" and row == 3)
		or (kind == "music" and row == 4)
	)
	if accepts_kind and kind in ["background", "music"]:
		var track := "background" if kind == "background" else "music"
		accepts_kind = target_step < _timeline_anchor_count() \
			and _timeline_range_is_available(track, target_step, target_step + 1)
	if accepts_kind and kind == "expression":
		var character_key := str(payload.get("character_key", ""))
		accepts_kind = not character_key.is_empty() and _active_character_name_before_index(row, insert_index) == character_key
	if not accepts_kind:
		_clear_timeline_drop_target()
		return false
	_set_timeline_drop_target(row, target_step)
	_set_timeline_drag_preview_accepted(true)
	return true

func _can_drop_timeline_block(at_position: Vector2, payload: Dictionary, target_control: Control) -> bool:
	var block_any: Variant = payload.get("block", null)
	if not (block_any is ScriptBlock):
		_clear_timeline_drop_target()
		return false
	var dragged_block := block_any as ScriptBlock
	var source_index := script_blocks.find(dragged_block)
	if source_index < 0:
		_clear_timeline_drop_target()
		return false
	var local_position := _timeline_local_position(target_control, at_position)
	var row := _timeline_row_at_y(local_position.y)
	var target_step := _timeline_step_at_x(local_position.x)
	var source_step := _timeline_column_for_block(dragged_block)
	if _is_timeline_persistent_type(dragged_block.block_type):
		if row != _timeline_row_for_block(dragged_block.block_type):
			_clear_timeline_drop_target()
			return false
		var clip := _timeline_clip_for_block(dragged_block)
		var limits := _timeline_trim_limits(dragged_block)
		if clip.is_empty() or limits.is_empty() or not bool(clip.get("editable", false)):
			_clear_timeline_drop_target()
			return false
		var duration := int(clip.get("end", source_step + 1)) - int(clip.get("start", source_step))
		var minimum_start := int(limits.get("minimum_start", 0))
		var maximum_start := int(limits.get("maximum_end", _timeline_anchor_count())) - duration
		var clip_target := clampi(target_step, minimum_start, maximum_start)
		if clip_target == source_step:
			_clear_timeline_drop_target()
			return false
		_set_timeline_drop_target(row, clip_target)
		_set_timeline_drag_preview_accepted(true)
		return true
	var normalized_target := _normalized_timeline_target_step(dragged_block, target_step)
	if row != _timeline_row_for_block(dragged_block.block_type):
		_clear_timeline_drop_target()
		return false
	if normalized_target == source_step:
		var same_cell_plan := _timeline_same_cell_reorder_plan(
			dragged_block,
			_timeline_block_for_control(target_control),
			at_position.x >= target_control.size.x * 0.5
		)
		if same_cell_plan.is_empty():
			_clear_timeline_drop_target()
			return false
	_set_timeline_drop_target(row, target_step)
	_set_timeline_drag_preview_accepted(true)
	return true

func _drop_resource_on_timeline(at_position: Vector2, data: Variant, target_control: Control) -> void:
	if not _can_drop_resource_on_timeline(at_position, data, target_control):
		return
	var payload := data as Dictionary
	var local_position := _timeline_local_position(target_control, at_position)
	if str(payload.get("drag_type", "")) == "beta_editor_block":
		_drop_timeline_block(payload, local_position, target_control, at_position)
		return
	var row := _timeline_row_at_y(local_position.y)
	var target_step := _timeline_step_at_x(local_position.x)
	var insert_index := _timeline_script_insert_index_for_step(target_step, script_blocks)
	var kind := str(payload.get("kind", ""))
	var key := str(payload.get("key", ""))
	var display_name := str(payload.get("display", key.get_file().get_basename()))
	_clear_timeline_drop_target()
	match kind:
		"character":
			var expressions := _get_character_expressions(key)
			var default_expression := "" if expressions.is_empty() else str(expressions[0])
			var block_type := BlockType.SHOW_CHARACTER_1 if row == 1 else BlockType.SHOW_CHARACTER_2
			_insert_test_block_animated(block_type, {
				"character_name": key,
				"expression": default_expression,
				"x_position": 0.28 if row == 1 else 0.72,
			}, "拖入角色%d：%s" % [row, display_name], insert_index, local_position, true)
		"expression":
			var block_type := BlockType.CHANGE_EXPRESSION_1 if row == 1 else BlockType.CHANGE_EXPRESSION_2
			_insert_test_block_animated(block_type, {"expression": key}, "角色%d切换表情：%s" % [row, display_name], insert_index, local_position, true)
		"background":
			_insert_timeline_clip_animated(
				"background",
				BlockType.SHOW_BACKGROUND,
				{"background_path": key, "fade_time": 0.3},
				target_step,
				target_step + 1,
				"拖入背景：" + display_name,
				local_position
			)
		"music":
			_insert_timeline_clip_animated(
				"music",
				BlockType.MUSIC,
				{"music_path": key},
				target_step,
				target_step + 1,
				"拖入音乐：" + display_name,
				local_position
			)

func _drop_timeline_block(payload: Dictionary, local_position: Vector2, target_control: Control, target_position: Vector2) -> void:
	var block_any: Variant = payload.get("block", null)
	if not (block_any is ScriptBlock):
		_clear_timeline_drop_target()
		return
	var dragged_block := block_any as ScriptBlock
	_commit_active_property_editor()
	var source_index := script_blocks.find(dragged_block)
	if source_index < 0:
		_clear_timeline_drop_target()
		return
	var target_step := _timeline_step_at_x(local_position.x)
	var source_step := _timeline_column_for_block(dragged_block)
	if _is_timeline_persistent_type(dragged_block.block_type):
		var clip := _timeline_clip_for_block(dragged_block)
		var limits := _timeline_trim_limits(dragged_block)
		if clip.is_empty() or limits.is_empty():
			_clear_timeline_drop_target()
			return
		var duration := int(clip.get("end", source_step + 1)) - int(clip.get("start", source_step))
		var minimum_start := int(limits.get("minimum_start", 0))
		var maximum_start := int(limits.get("maximum_end", _timeline_anchor_count())) - duration
		var new_start := clampi(target_step, minimum_start, maximum_start)
		var previous_positions := _capture_timeline_card_positions()
		_clear_timeline_drop_target()
		_apply_timeline_clip_range_transaction(
			dragged_block,
			new_start,
			new_start + duration,
			previous_positions,
			"移动%s范围" % _get_block_type_name(dragged_block.block_type)
		)
		return
	var normalized_target := _normalized_timeline_target_step(dragged_block, target_step)
	var same_cell_plan: Dictionary = {}
	if normalized_target == source_step:
		same_cell_plan = _timeline_same_cell_reorder_plan(
			dragged_block,
			_timeline_block_for_control(target_control),
			target_position.x >= target_control.size.x * 0.5
		)
		if same_cell_plan.is_empty():
			_clear_timeline_drop_target()
			return
	var previous_positions := _capture_timeline_card_positions()
	if same_cell_plan.is_empty():
		_move_timeline_block_to_step(dragged_block, normalized_target)
	else:
		_apply_timeline_same_cell_reorder(same_cell_plan)
	_selected_test_index = script_blocks.find(dragged_block)
	_save_state_label.text = "已保存"
	_add_history(
		"调整剧情步 %d 内的事件顺序" % (normalized_target + 1)
		if not same_cell_plan.is_empty()
		else "移动事件到剧情步 %d" % (normalized_target + 1)
	)
	_rebuild_timeline()
	_refresh_validation_badge()
	_select_test_block(_selected_test_index)
	_animate_timeline_relayout(previous_positions, dragged_block, local_position, true)
	_clear_timeline_drop_target()

func _timeline_local_position(target_control: Control, at_position: Vector2) -> Vector2:
	if target_control == _timeline_surface:
		return at_position
	return target_control.get_global_rect().position + at_position - _timeline_surface.get_global_rect().position

func _timeline_row_at_y(local_y: float) -> int:
	for row in range(TIMELINE_ROW_Y.size()):
		var row_start: float = float(TIMELINE_ROW_Y[row])
		var row_end: float = row_start + TIMELINE_ROW_HEIGHT
		if local_y >= row_start and local_y < row_end:
			return row
	return -1

func _timeline_row_bounds() -> Array[Vector2]:
	var bounds: Array[Vector2] = []
	for row in range(TIMELINE_ROW_Y.size()):
		var row_start: float = float(TIMELINE_ROW_Y[row])
		bounds.append(Vector2(row_start, row_start + TIMELINE_ROW_HEIGHT))
	return bounds

func _timeline_step_at_x(local_x: float) -> int:
	var anchor_count := _timeline_anchor_count()
	return clampi(int(floor((local_x - TIMELINE_START_X) / TIMELINE_STEP)), 0, anchor_count)

func _timeline_script_insert_index_for_step(target_step: int, blocks: Array) -> int:
	var anchor_step := 0
	for index in range(blocks.size()):
		var block := blocks[index] as ScriptBlock
		if block == null or not _is_timeline_anchor_type(block.block_type):
			continue
		if anchor_step >= target_step:
			return index
		anchor_step += 1
	return blocks.size()

func _normalized_timeline_target_step(block: ScriptBlock, target_step: int) -> int:
	var anchor_count := _timeline_anchor_count()
	if _is_timeline_anchor_type(block.block_type):
		return clampi(target_step, 0, maxi(0, anchor_count - 1))
	return clampi(target_step, 0, anchor_count)

func _timeline_anchor_count() -> int:
	var layout := _timeline_layout if not _timeline_layout.is_empty() else _build_timeline_layout()
	if layout.has("anchor_count"):
		return int(layout.get("anchor_count", 0))
	var count := 0
	for candidate_any in script_blocks:
		var candidate := candidate_any as ScriptBlock
		if candidate != null and _is_timeline_anchor_type(candidate.block_type):
			count += 1
	return count

func _timeline_block_for_control(control: Control) -> ScriptBlock:
	if control == null or not control.has_meta("timeline_block"):
		return null
	var block_any: Variant = control.get_meta("timeline_block", null)
	return block_any as ScriptBlock if block_any is ScriptBlock else null

func _timeline_same_cell_reorder_plan(dragged_block: ScriptBlock, target_block: ScriptBlock, insert_after: bool) -> Dictionary:
	if dragged_block == null or target_block == null or dragged_block == target_block:
		return {}
	var layout := _timeline_layout if not _timeline_layout.is_empty() else _build_timeline_layout()
	var column_by_id := layout.get("column_by_id", {}) as Dictionary
	var source_column := int(column_by_id.get(dragged_block.get_instance_id(), -1))
	var target_column := int(column_by_id.get(target_block.get_instance_id(), -1))
	var source_row := _timeline_row_for_block(dragged_block.block_type)
	if source_column < 0 or source_column != target_column or source_row != _timeline_row_for_block(target_block.block_type):
		return {}

	var cell_indices: Array[int] = []
	var original_blocks: Array[ScriptBlock] = []
	for index in range(script_blocks.size()):
		var candidate := script_blocks[index] as ScriptBlock
		if candidate == null or _timeline_row_for_block(candidate.block_type) != source_row:
			continue
		if int(column_by_id.get(candidate.get_instance_id(), -1)) != source_column:
			continue
		cell_indices.append(index)
		original_blocks.append(candidate)
	var source_rank := original_blocks.find(dragged_block)
	if source_rank < 0 or not original_blocks.has(target_block):
		return {}
	var reordered := original_blocks.duplicate()
	reordered.remove_at(source_rank)
	var target_rank := reordered.find(target_block)
	if target_rank < 0:
		return {}
	var insert_rank := target_rank + (1 if insert_after else 0)
	reordered.insert(clampi(insert_rank, 0, reordered.size()), dragged_block)
	var changed := false
	for rank in range(original_blocks.size()):
		if original_blocks[rank] != reordered[rank]:
			changed = true
			break
	if not changed:
		return {}
	return {
		"indices": cell_indices,
		"blocks": reordered,
	}

func _apply_timeline_same_cell_reorder(plan: Dictionary) -> void:
	var indices := plan.get("indices", []) as Array
	var blocks := plan.get("blocks", []) as Array
	if indices.size() != blocks.size() or indices.is_empty():
		return
	for rank in range(indices.size()):
		script_blocks[int(indices[rank])] = blocks[rank]
	_rebuild_script_sequence_ui()
	_save_project()
	_validate_all_blocks()

func _move_timeline_block_to_step(dragged_block: ScriptBlock, target_step: int) -> void:
	if _is_timeline_anchor_type(dragged_block.block_type):
		var anchor_indices: Array[int] = []
		var anchors: Array[ScriptBlock] = []
		for index in range(script_blocks.size()):
			var candidate := script_blocks[index] as ScriptBlock
			if candidate != null and _is_timeline_anchor_type(candidate.block_type):
				anchor_indices.append(index)
				anchors.append(candidate)
		var source_rank := anchors.find(dragged_block)
		if source_rank < 0:
			return
		anchors.remove_at(source_rank)
		anchors.insert(clampi(target_step, 0, anchors.size()), dragged_block)
		for rank in range(anchor_indices.size()):
			script_blocks[anchor_indices[rank]] = anchors[rank]
	else:
		var source_index := script_blocks.find(dragged_block)
		if source_index < 0:
			return
		script_blocks.remove_at(source_index)
		var insert_index := _timeline_script_insert_index_for_step(target_step, script_blocks)
		script_blocks.insert(insert_index, dragged_block)
	_rebuild_script_sequence_ui()
	_save_project()
	_validate_all_blocks()

func _active_character_name_before_index(slot: int, insert_index: int) -> String:
	var active_name := ""
	for index in range(clampi(insert_index, 0, script_blocks.size())):
		var block: ScriptBlock = script_blocks[index]
		if block.block_type == BlockType.HIDE_ALL_CHARACTERS:
			active_name = ""
		elif slot == 1:
			if block.block_type == BlockType.SHOW_CHARACTER_1:
				active_name = str(block.params.get("character_name", ""))
			elif block.block_type == BlockType.HIDE_CHARACTER_1:
				active_name = ""
		elif slot == 2:
			if block.block_type == BlockType.SHOW_CHARACTER_2:
				active_name = str(block.params.get("character_name", ""))
			elif block.block_type == BlockType.HIDE_CHARACTER_2:
				active_name = ""
	return active_name

func _clear_timeline_drop_target() -> void:
	_set_timeline_drop_target(-1, -1)

func _set_timeline_drop_target(row: int, index: int) -> void:
	if _timeline_overlay != null and is_instance_valid(_timeline_overlay):
		_timeline_overlay.set_drop_target(row, index)
	_set_timeline_drag_preview_accepted(false)

func _capture_timeline_card_positions() -> Dictionary:
	var positions: Dictionary = {}
	for index in range(script_blocks.size()):
		var card := _timeline_cards.get(index, null) as Control
		var block := script_blocks[index] as ScriptBlock
		if card != null and is_instance_valid(card) and block != null:
			positions[block.get_instance_id()] = Rect2(card.position, card.size)
	return positions

func _animate_timeline_relayout(previous_positions: Dictionary, focus_block: ScriptBlock, landing_position: Vector2, from_drag: bool) -> void:
	if _timeline_surface == null or not is_instance_valid(_timeline_surface):
		return
	var tween := create_tween().set_parallel(true)
	var has_animation := false
	for index in range(script_blocks.size()):
		var block := script_blocks[index] as ScriptBlock
		var card := _timeline_cards.get(index, null) as Control
		if block == null or card == null or not is_instance_valid(card):
			continue
		var final_rect := Rect2(card.position, card.size)
		var block_id := block.get_instance_id()
		if previous_positions.has(block_id):
			var start_rect := previous_positions[block_id] as Rect2
			if start_rect.position.distance_to(final_rect.position) > 0.5 or start_rect.size.distance_to(final_rect.size) > 0.5:
				card.position = start_rect.position
				card.size = start_rect.size
				tween.tween_property(card, "position", final_rect.position, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				tween.tween_property(card, "size", final_rect.size, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				has_animation = true
		if block == focus_block:
			card.pivot_offset = card.size * 0.5
			card.scale = Vector2(0.80, 0.80)
			card.modulate.a = 0.42
			if from_drag and not previous_positions.has(block_id):
				card.position = landing_position - card.size * 0.5
				tween.tween_property(card, "position", final_rect.position, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tween.tween_property(card, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_property(card, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			has_animation = true
	if not has_animation:
		tween.kill()

func _is_timeline_anchor_type(block_type: int) -> bool:
	return block_type in [BlockType.TEXT_ONLY, BlockType.DIALOG]

func _is_background_state_type(block_type: int) -> bool:
	return block_type in [BlockType.BACKGROUND, BlockType.SHOW_BACKGROUND, BlockType.HIDE_BACKGROUND, BlockType.HIDE_BACKGROUND_FADE]

func _is_background_persistent_type(block_type: int) -> bool:
	return block_type in [BlockType.BACKGROUND, BlockType.SHOW_BACKGROUND]

func _is_music_state_type(block_type: int) -> bool:
	return block_type in [BlockType.MUSIC, BlockType.CHANGE_MUSIC, BlockType.STOP_MUSIC]

func _is_music_persistent_type(block_type: int) -> bool:
	return block_type in [BlockType.MUSIC, BlockType.CHANGE_MUSIC]

func _is_timeline_persistent_type(block_type: int) -> bool:
	return _is_background_persistent_type(block_type) or _is_music_persistent_type(block_type)

func _timeline_track_for_block_type(block_type: int) -> String:
	if _is_background_state_type(block_type):
		return "background"
	if _is_music_state_type(block_type):
		return "music"
	return ""

func _is_timeline_track_start(track: String, block_type: int) -> bool:
	return (
		_is_background_persistent_type(block_type)
		if track == "background"
		else _is_music_persistent_type(block_type)
	)

func _is_timeline_track_terminal(track: String, block_type: int) -> bool:
	return (
		block_type in [BlockType.HIDE_BACKGROUND, BlockType.HIDE_BACKGROUND_FADE]
		if track == "background"
		else block_type == BlockType.STOP_MUSIC
	)

func _timeline_track_state_matches(track: String, block_type: int) -> bool:
	return _is_background_state_type(block_type) if track == "background" else _is_music_state_type(block_type)

func _build_timeline_track_clips(track: String, column_by_id: Dictionary, anchor_count: int) -> Array[Dictionary]:
	var state_blocks: Array[ScriptBlock] = []
	for block_any in script_blocks:
		var block := block_any as ScriptBlock
		if block != null and _timeline_track_state_matches(track, block.block_type):
			state_blocks.append(block)
	var clips: Array[Dictionary] = []
	for state_index in range(state_blocks.size()):
		var start_block := state_blocks[state_index]
		if not _is_timeline_track_start(track, start_block.block_type):
			continue
		var start_column := int(column_by_id.get(start_block.get_instance_id(), 0))
		var end_column := anchor_count
		var terminal: ScriptBlock = null
		var next_start: ScriptBlock = null
		if state_index + 1 < state_blocks.size():
			var next_state := state_blocks[state_index + 1]
			end_column = int(column_by_id.get(next_state.get_instance_id(), start_column))
			if _is_timeline_track_terminal(track, next_state.block_type):
				terminal = next_state
			elif _is_timeline_track_start(track, next_state.block_type):
				next_start = next_state
		var has_real_duration := start_column < anchor_count and end_column > start_column
		clips.append({
			"track": track,
			"start_block": start_block,
			"end_terminal": terminal,
			"next_start": next_start,
			"start": start_column,
			# 保留真实边界。零时长旧数据不能伪装成一格有效片段，
			# 否则界面会与 play→stop / show→hide 的实际执行顺序不一致。
			"end": end_column,
			"editable": has_real_duration,
		})
	return clips

func _build_timeline_layout() -> Dictionary:
	var column_by_id: Dictionary = {}
	var slot_by_id: Dictionary = {}
	var slot_count_by_id: Dictionary = {}
	var span_by_id: Dictionary = {}
	var anchor_index_by_column: Dictionary = {}
	var current_column := 0
	var maximum_column := 0

	for index in range(script_blocks.size()):
		var block := script_blocks[index] as ScriptBlock
		if block == null:
			continue
		var block_id := block.get_instance_id()
		column_by_id[block_id] = current_column
		maximum_column = maxi(maximum_column, current_column)
		if _is_timeline_anchor_type(block.block_type):
			anchor_index_by_column[current_column] = index
			current_column += 1

	var column_count := maxi(1, maxi(current_column, maximum_column + 1))
	var background_clips := _build_timeline_track_clips("background", column_by_id, current_column)
	var music_clips := _build_timeline_track_clips("music", column_by_id, current_column)
	var clip_by_id: Dictionary = {}
	var paired_terminal_ids: Dictionary = {}
	for clips_any in [background_clips, music_clips]:
		var clips := clips_any as Array[Dictionary]
		for clip in clips:
			var start_block := clip.get("start_block") as ScriptBlock
			if start_block == null:
				continue
			var block_id := start_block.get_instance_id()
			var start_column := int(clip.get("start", 0))
			var end_column := int(clip.get("end", start_column))
			clip_by_id[block_id] = clip
			if bool(clip.get("editable", false)):
				span_by_id[block_id] = end_column - start_column
				column_count = maxi(column_count, end_column)
			var terminal := clip.get("end_terminal") as ScriptBlock
			if terminal != null and bool(clip.get("editable", false)):
				paired_terminal_ids[terminal.get_instance_id()] = true

	var cell_groups: Dictionary = {}
	for block_any in script_blocks:
		var block := block_any as ScriptBlock
		if block == null or paired_terminal_ids.has(block.get_instance_id()):
			continue
		var block_id := block.get_instance_id()
		var row := _timeline_row_for_block(block.block_type)
		var column := int(column_by_id.get(block_id, 0))
		var cell_key := "%d:%d" % [row, column]
		if not cell_groups.has(cell_key):
			cell_groups[cell_key] = []
		(cell_groups[cell_key] as Array).append(block_id)
	for group_any in cell_groups.values():
		var group := group_any as Array
		for slot in range(group.size()):
			var block_id := int(group[slot])
			slot_by_id[block_id] = slot
			slot_count_by_id[block_id] = group.size()

	return {
		"column_by_id": column_by_id,
		"slot_by_id": slot_by_id,
		"slot_count_by_id": slot_count_by_id,
		"span_by_id": span_by_id,
		"clip_by_id": clip_by_id,
		"track_clips": {"background": background_clips, "music": music_clips},
		"paired_terminal_ids": paired_terminal_ids,
		"anchor_index_by_column": anchor_index_by_column,
		"anchor_count": current_column,
		"column_count": column_count,
	}

func _timeline_card_rect(_index: int, block: ScriptBlock, layout: Dictionary) -> Rect2:
	var block_id := block.get_instance_id()
	var column_by_id := layout.get("column_by_id", {}) as Dictionary
	var slot_by_id := layout.get("slot_by_id", {}) as Dictionary
	var slot_count_by_id := layout.get("slot_count_by_id", {}) as Dictionary
	var span_by_id := layout.get("span_by_id", {}) as Dictionary
	var column := int(column_by_id.get(block_id, 0))
	var row := _timeline_row_for_block(block.block_type)
	var slot := int(slot_by_id.get(block_id, 0))
	var slot_count := maxi(1, int(slot_count_by_id.get(block_id, 1)))
	var available_width := (
		TIMELINE_STEP
		if row == 0 or slot_count > 1
		else TIMELINE_COMPACT_CELL_WIDTH
	)
	var cell_width := available_width
	var natural_slot_width := cell_width / float(slot_count)
	var slot_width := maxf(1.0, natural_slot_width)
	var slot_stride := natural_slot_width
	var x := TIMELINE_START_X + float(column) * TIMELINE_STEP + float(slot) * slot_stride
	var width := slot_width
	var span := int(span_by_id.get(block_id, 1))
	if span > 1:
		var end_x := TIMELINE_START_X + float(column + span) * TIMELINE_STEP
		width = maxf(slot_width, end_x - x)
	return Rect2(
		Vector2(x, TIMELINE_ROW_Y[row]),
		Vector2(maxf(1.0, width - 1.0), TIMELINE_ROW_HEIGHT - 1.0)
	)

func _timeline_column_for_block(block: ScriptBlock) -> int:
	if block == null:
		return -1
	var layout := _timeline_layout if not _timeline_layout.is_empty() else _build_timeline_layout()
	var column_by_id := layout.get("column_by_id", {}) as Dictionary
	return int(column_by_id.get(block.get_instance_id(), -1))

func _timeline_column_for_index(index: int) -> int:
	if index < 0 or index >= script_blocks.size():
		return -1
	return _timeline_column_for_block(script_blocks[index] as ScriptBlock)

func _timeline_clip_for_block(block: ScriptBlock) -> Dictionary:
	if block == null:
		return {}
	var layout := _timeline_layout if not _timeline_layout.is_empty() else _build_timeline_layout()
	var clip_by_id := layout.get("clip_by_id", {}) as Dictionary
	var clip_any: Variant = clip_by_id.get(block.get_instance_id(), {})
	return (clip_any as Dictionary).duplicate() if typeof(clip_any) == TYPE_DICTIONARY else {}

func _timeline_track_clips(track: String) -> Array[Dictionary]:
	var layout := _timeline_layout if not _timeline_layout.is_empty() else _build_timeline_layout()
	var tracks := layout.get("track_clips", {}) as Dictionary
	var source_any: Variant = tracks.get(track, [])
	var result: Array[Dictionary] = []
	if typeof(source_any) != TYPE_ARRAY:
		return result
	for clip_any in source_any as Array:
		if typeof(clip_any) == TYPE_DICTIONARY:
			result.append((clip_any as Dictionary).duplicate())
	return result

func _timeline_trim_limits(block: ScriptBlock) -> Dictionary:
	var track := _timeline_track_for_block_type(block.block_type) if block != null else ""
	if track.is_empty():
		return {}
	var clips := _timeline_track_clips(track)
	for index in range(clips.size()):
		var clip := clips[index]
		if clip.get("start_block") != block:
			continue
		var minimum_start := 0
		var maximum_end := _timeline_anchor_count()
		if index > 0:
			minimum_start = int(clips[index - 1].get("end", 0))
		if index + 1 < clips.size():
			maximum_end = int(clips[index + 1].get("start", maximum_end))
		return {
			"minimum_start": minimum_start,
			"maximum_end": maximum_end,
			"clip_index": index,
			"track": track,
		}
	return {}

func _timeline_range_is_available(track: String, start: int, end: int, ignored_block: ScriptBlock = null) -> bool:
	if start < 0 or end <= start or end > _timeline_anchor_count():
		return false
	for clip in _timeline_track_clips(track):
		if clip.get("start_block") == ignored_block:
			continue
		var other_start := int(clip.get("start", 0))
		var other_end := int(clip.get("end", other_start + 1))
		if start < other_end and end > other_start:
			return false
	return true

func _rewrite_timeline_track_clips(track: String, clips: Array[Dictionary]) -> void:
	# 记录重写前的全局顺序。轨道事件重新插入同一剧情步时按该顺序归位，
	# 避免“最后编辑音乐/背景的那条轨”反复改变跨轨 await 的先后顺序。
	var original_order_by_id: Dictionary = {}
	for original_index in range(script_blocks.size()):
		var original_block := script_blocks[original_index] as ScriptBlock
		if original_block != null:
			original_order_by_id[original_block.get_instance_id()] = original_index
	var valid_terminal_ids := (_build_timeline_layout().get("paired_terminal_ids", {}) as Dictionary).duplicate()
	var managed_blocks: Array[ScriptBlock] = []
	for clip in clips:
		var start_block := clip.get("start_block") as ScriptBlock
		var terminal := clip.get("end_terminal") as ScriptBlock
		if start_block != null and not managed_blocks.has(start_block):
			managed_blocks.append(start_block)
		if terminal != null and not managed_blocks.has(terminal):
			managed_blocks.append(terminal)
	for block in managed_blocks:
		script_blocks.erase(block)

	clips.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_start := int(a.get("start", 0))
		var b_start := int(b.get("start", 0))
		if a_start == b_start:
			return int(a.get("sort_order", 0)) < int(b.get("sort_order", 0))
		return a_start < b_start
	)
	var operations: Array[Dictionary] = []
	var touched_steps: Dictionary = {}
	for index in range(clips.size()):
		var clip := clips[index]
		var start_block := clip.get("start_block") as ScriptBlock
		if start_block == null:
			continue
		var start := int(clip.get("start", 0))
		var end := int(clip.get("end", start + 1))
		if track == "music":
			var connects_to_previous := index > 0 and int(clips[index - 1].get("end", -1)) == start
			start_block.block_type = BlockType.CHANGE_MUSIC if connects_to_previous else BlockType.MUSIC
		operations.append({
			"step": start,
			"order": index * 2,
			"phase": 1,
			"original_order": int(original_order_by_id.get(start_block.get_instance_id(), 1_000_000 + index * 2)),
			"block": start_block,
		})
		touched_steps[start] = true
		var next_start := int(clips[index + 1].get("start", -1)) if index + 1 < clips.size() else -1
		var needs_terminal := next_start < 0 or end < next_start
		if not needs_terminal:
			continue
		var terminal := clip.get("end_terminal") as ScriptBlock
		if terminal == null or not _is_timeline_track_terminal(track, terminal.block_type):
			terminal = ScriptBlock.new(
				BlockType.HIDE_BACKGROUND
				if track == "background"
				else BlockType.STOP_MUSIC
			)
		operations.append({
			"step": end,
			"order": index * 2 + 1,
			"phase": 0,
			"original_order": int(original_order_by_id.get(terminal.get_instance_id(), 1_000_000 + index * 2 + 1)),
			"block": terminal,
		})
		valid_terminal_ids[terminal.get_instance_id()] = true
		touched_steps[end] = true

	operations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_step := int(a.get("step", 0))
		var b_step := int(b.get("step", 0))
		if a_step == b_step:
			return int(a.get("order", 0)) < int(b.get("order", 0))
		return a_step < b_step
	)
	for operation in operations:
		var step := int(operation.get("step", 0))
		var block := operation.get("block") as ScriptBlock
		if block == null:
			continue
		var insert_index := _timeline_stable_insert_index_for_step(
			step,
			int(operation.get("phase", 1)),
			int(operation.get("original_order", 1_000_000)),
			original_order_by_id,
			valid_terminal_ids
		)
		script_blocks.insert(insert_index, block)
	_normalize_timeline_boundary_phases(touched_steps, original_order_by_id)

func _timeline_boundary_phase(block: ScriptBlock, valid_terminal_ids: Dictionary) -> int:
	if block == null:
		return 2
	var track := _timeline_track_for_block_type(block.block_type)
	if not track.is_empty() \
		and _is_timeline_track_terminal(track, block.block_type) \
		and valid_terminal_ids.has(block.get_instance_id()):
		return 0
	if _is_timeline_persistent_type(block.block_type):
		return 1
	return 2

func _timeline_stable_insert_index_for_step(step: int, phase: int, original_order: int, original_order_by_id: Dictionary, valid_terminal_ids: Dictionary) -> int:
	var anchor_step := 0
	var segment_start := 0
	var segment_end := script_blocks.size()
	for index in range(script_blocks.size()):
		var candidate := script_blocks[index] as ScriptBlock
		if candidate == null or not _is_timeline_anchor_type(candidate.block_type):
			continue
		if anchor_step == step:
			segment_end = index
			break
		anchor_step += 1
		segment_start = index + 1
	if step >= anchor_step and segment_end == script_blocks.size():
		segment_start = mini(segment_start, segment_end)
	for index in range(segment_start, segment_end):
		var candidate := script_blocks[index] as ScriptBlock
		if candidate == null:
			continue
		var candidate_phase := _timeline_boundary_phase(candidate, valid_terminal_ids)
		var candidate_order := int(original_order_by_id.get(candidate.get_instance_id(), 1_000_000))
		if candidate_phase > phase or (candidate_phase == phase and candidate_order > original_order):
			return index
	return segment_end

func _normalize_timeline_boundary_phases(touched_steps: Dictionary, original_order_by_id: Dictionary) -> void:
	if touched_steps.is_empty():
		return
	var fresh_layout := _build_timeline_layout()
	var valid_terminal_ids := fresh_layout.get("paired_terminal_ids", {}) as Dictionary
	var current_order_by_id: Dictionary = {}
	for index in range(script_blocks.size()):
		var block := script_blocks[index] as ScriptBlock
		if block != null:
			current_order_by_id[block.get_instance_id()] = index
	var rebuilt: Array[ScriptBlock] = []
	var segment: Array[ScriptBlock] = []
	var step := 0
	for block_any in script_blocks:
		var block := block_any as ScriptBlock
		if block == null:
			continue
		if not _is_timeline_anchor_type(block.block_type):
			segment.append(block)
			continue
		_append_timeline_boundary_segment(
			rebuilt,
			segment,
			bool(touched_steps.get(step, false)),
			original_order_by_id,
			current_order_by_id,
			valid_terminal_ids
		)
		segment.clear()
		rebuilt.append(block)
		step += 1
	_append_timeline_boundary_segment(
		rebuilt,
		segment,
		bool(touched_steps.get(step, false)),
		original_order_by_id,
		current_order_by_id,
		valid_terminal_ids
	)
	script_blocks.clear()
	script_blocks.append_array(rebuilt)

func _append_timeline_boundary_segment(output: Array[ScriptBlock], segment: Array[ScriptBlock], should_sort: bool, original_order_by_id: Dictionary, current_order_by_id: Dictionary, valid_terminal_ids: Dictionary) -> void:
	if should_sort and segment.size() > 1:
		segment.sort_custom(func(a: ScriptBlock, b: ScriptBlock) -> bool:
			var phase_a := _timeline_boundary_phase(a, valid_terminal_ids)
			var phase_b := _timeline_boundary_phase(b, valid_terminal_ids)
			if phase_a != phase_b:
				return phase_a < phase_b
			var order_a := int(original_order_by_id.get(a.get_instance_id(), current_order_by_id.get(a.get_instance_id(), 1_000_000)))
			var order_b := int(original_order_by_id.get(b.get_instance_id(), current_order_by_id.get(b.get_instance_id(), 1_000_000)))
			return order_a < order_b
		)
	output.append_array(segment)

func _finalize_timeline_clip_transaction(selected: ScriptBlock, history_text: String, previous_positions: Dictionary) -> void:
	_rebuild_script_sequence_ui()
	_save_project()
	_validate_all_blocks()
	_save_state_label.text = "已保存"
	_add_history(history_text)
	_rebuild_timeline()
	_refresh_validation_badge()
	if selected != null and script_blocks.has(selected):
		_select_test_block(script_blocks.find(selected))
	else:
		_selected_test_index = -1
		selected_block = null
		_refresh_property_panel()
	_animate_timeline_relayout(previous_positions, null, Vector2.ZERO, false)

func _apply_timeline_clip_range_transaction(block: ScriptBlock, start: int, end: int, previous_positions: Dictionary, history_text: String) -> void:
	if block == null or not script_blocks.has(block):
		return
	var track := _timeline_track_for_block_type(block.block_type)
	var limits := _timeline_trim_limits(block)
	if track.is_empty() or limits.is_empty():
		return
	start = clampi(start, int(limits.get("minimum_start", 0)), end - 1)
	end = clampi(end, start + 1, int(limits.get("maximum_end", _timeline_anchor_count())))
	var clips := _timeline_track_clips(track)
	var changed := false
	for clip in clips:
		if clip.get("start_block") == block:
			clip["start"] = start
			clip["end"] = end
			changed = true
			break
	if not changed:
		return
	_rewrite_timeline_track_clips(track, clips)
	_finalize_timeline_clip_transaction(block, history_text, previous_positions)

func _insert_timeline_clip_animated(track: String, block_type: int, params: Dictionary, start: int, end: int, history_text: String, landing_position: Vector2, terminal_type: int = -1, terminal_params: Dictionary = {}) -> void:
	if not _timeline_range_is_available(track, start, end):
		return
	_commit_active_property_editor()
	var previous_positions := _capture_timeline_card_positions()
	var clips := _timeline_track_clips(track)
	var block := ScriptBlock.new(block_type)
	block.params = params.duplicate(true)
	var terminal: ScriptBlock = null
	if _is_timeline_track_terminal(track, terminal_type):
		terminal = ScriptBlock.new(terminal_type)
		terminal.params = terminal_params.duplicate(true)
	clips.append({
		"track": track,
		"start_block": block,
		"end_terminal": terminal,
		"next_start": null,
		"start": start,
		"end": end,
		"editable": true,
		"sort_order": clips.size(),
	})
	_rewrite_timeline_track_clips(track, clips)
	_finalize_timeline_clip_transaction(block, history_text, previous_positions)
	var card := _timeline_cards.get(script_blocks.find(block)) as Button
	if card != null and is_instance_valid(card):
		card.pivot_offset = card.size * 0.5
		card.scale = Vector2(0.82, 0.82)
		card.modulate.a = 0.45
		if landing_position != Vector2.ZERO:
			card.position = landing_position - card.size * 0.5
		var final_rect := _timeline_card_rect(script_blocks.find(block), block, _timeline_layout)
		var tween := card.create_tween().set_parallel(true)
		tween.tween_property(card, "position", final_rect.position, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_property(card, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(card, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _rebuild_timeline() -> void:
	if _timeline_surface == null:
		return
	_clear_beta_children(_timeline_surface)
	_timeline_cards.clear()
	_timeline_overlay = null
	_timeline_layout = _build_timeline_layout()
	var paired_terminal_ids := _timeline_layout.get("paired_terminal_ids", {}) as Dictionary
	var column_count := int(_timeline_layout.get("column_count", 1))
	var add_column := _timeline_anchor_count()
	var display_column_count := maxi(column_count, add_column + 1)
	var content_width := maxf(900.0, TIMELINE_START_X + float(display_column_count) * TIMELINE_STEP)
	_timeline_surface.configure(display_column_count, content_width)

	for index in range(script_blocks.size()):
		var block = script_blocks[index]
		if paired_terminal_ids.has(block.get_instance_id()):
			continue
		var card := Button.new()
		card.text = _timeline_card_text(index, block)
		card.tooltip_text = block.get_summary()
		card.clip_text = true
		var card_rect := _timeline_card_rect(index, block, _timeline_layout)
		card.position = card_rect.position
		card.size = card_rect.size
		card.pressed.connect(_on_timeline_card_pressed.bind(block))
		card.gui_input.connect(_on_timeline_card_gui_input.bind(block, card))
		var clip := _timeline_clip_for_block(block) if _is_timeline_persistent_type(block.block_type) else {}
		var invalid_range := not clip.is_empty() and not bool(clip.get("editable", false))
		card.set_meta("compatibility_warning", _is_role_three_type(block.block_type) or invalid_range)
		if invalid_range:
			card.tooltip_text += "\n范围首尾重合，实际会立即开始并停止；请删除后重新拖入。"
		_configure_timeline_button(card, index == _selected_test_index, bool(card.get_meta("compatibility_warning")))
		_bind_timeline_drop_target(card, block)
		_timeline_surface.add_child(card)
		_timeline_cards[index] = card
		if _is_timeline_persistent_type(block.block_type):
			_add_timeline_trim_handles(card, block)

	# 只保留一个对话入口；角色、背景和音乐统一从资源栏拖入。
	var add_button := Button.new()
	add_button.text = "＋ 对话"
	add_button.tooltip_text = "在末尾增加对话"
	add_button.position = Vector2(TIMELINE_START_X + float(add_column) * TIMELINE_STEP, TIMELINE_ROW_Y[0])
	add_button.size = Vector2(TIMELINE_STEP, TIMELINE_ROW_HEIGHT)
	_configure_timeline_button(add_button, false)
	add_button.pressed.connect(_on_timeline_add_pressed.bind(0))
	_bind_timeline_drop_target(add_button)
	_timeline_surface.add_child(add_button)

	_timeline_overlay = TimelineOverlay.new()
	_timeline_overlay.cell_width = TIMELINE_STEP
	_timeline_overlay.start_x = TIMELINE_START_X
	_timeline_overlay.configure(content_width, TIMELINE_SURFACE_HEIGHT, _timeline_row_bounds())
	_timeline_surface.add_child(_timeline_overlay)
	_timeline_overlay.set_playhead(_timeline_column_for_index(_selected_test_index))

func _add_timeline_trim_handles(card: Button, block: ScriptBlock) -> void:
	var clip := _timeline_clip_for_block(block)
	if clip.is_empty() or not bool(clip.get("editable", false)):
		return
	_create_timeline_trim_handle(card, block, TimelineTrimEdge.LEFT)
	_create_timeline_trim_handle(card, block, TimelineTrimEdge.RIGHT)

func _create_timeline_trim_handle(card: Button, block: ScriptBlock, edge: int) -> void:
	var handle := Control.new()
	handle.name = "LeftTrimHandle" if edge == TimelineTrimEdge.LEFT else "RightTrimHandle"
	handle.anchor_top = 0.0
	handle.anchor_bottom = 1.0
	handle.offset_top = 0.0
	handle.offset_bottom = 0.0
	if edge == TimelineTrimEdge.LEFT:
		handle.anchor_left = 0.0
		handle.anchor_right = 0.0
		handle.offset_left = 0.0
		handle.offset_right = TIMELINE_TRIM_HIT_WIDTH
	else:
		handle.anchor_left = 1.0
		handle.anchor_right = 1.0
		handle.offset_left = -TIMELINE_TRIM_HIT_WIDTH
		handle.offset_right = 0.0
	handle.mouse_filter = Control.MOUSE_FILTER_STOP
	handle.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	handle.z_index = 120
	var line := ColorRect.new()
	line.color = Color(COLOR_CYAN, 0.26)
	line.anchor_left = 0.0 if edge == TimelineTrimEdge.LEFT else 1.0
	line.anchor_top = 0.0
	line.anchor_right = line.anchor_left
	line.anchor_bottom = 1.0
	line.offset_left = 0.0 if edge == TimelineTrimEdge.LEFT else -2.0
	line.offset_right = 2.0 if edge == TimelineTrimEdge.LEFT else 0.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	handle.add_child(line)
	handle.set_meta("trim_line", line)
	handle.mouse_entered.connect(_set_timeline_trim_handle_hovered.bind(handle, true))
	handle.mouse_exited.connect(_set_timeline_trim_handle_hovered.bind(handle, false))
	handle.gui_input.connect(_on_timeline_trim_handle_gui_input.bind(block, edge, handle))
	card.add_child(handle)

func _set_timeline_trim_handle_hovered(handle: Control, hovered: bool) -> void:
	if handle == null or not is_instance_valid(handle):
		return
	var line := handle.get_meta("trim_line", null) as ColorRect
	if line == null:
		return
	var active := _timeline_trim_active and handle == _timeline_trim_handle
	line.color = Color(COLOR_CYAN, 0.96 if active or hovered else 0.26)

func _set_timeline_trim_handle_active(handle: Control, active: bool) -> void:
	if handle == null or not is_instance_valid(handle):
		return
	var line := handle.get_meta("trim_line", null) as ColorRect
	if line != null:
		line.color = Color(COLOR_CYAN, 0.96 if active else 0.26)

func _on_timeline_trim_handle_gui_input(event: InputEvent, block: ScriptBlock, edge: int, handle: Control) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed:
		return
	if mouse_event.button_index == MOUSE_BUTTON_RIGHT:
		handle.accept_event()
		_open_timeline_context_menu(block)
		return
	if mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	handle.accept_event()
	_start_timeline_trim(block, edge, handle)

func _start_timeline_trim(block: ScriptBlock, edge: int, handle: Control) -> void:
	if is_previewing \
		or _timeline_trim_active \
		or _timeline_pan_active \
		or _timeline_drag_in_progress \
		or block == null \
		or not script_blocks.has(block):
		return
	var clip := _timeline_clip_for_block(block)
	if clip.is_empty() or not bool(clip.get("editable", false)):
		return
	_commit_active_property_editor()
	var index := script_blocks.find(block)
	if index < 0:
		return
	_select_test_block(index)
	if _timeline_context_menu != null:
		_timeline_context_menu.hide()
	_clear_timeline_drop_target()
	_timeline_trim_active = true
	_timeline_trim_block = block
	_timeline_trim_edge = edge
	_timeline_trim_original_start = int(clip.get("start", 0))
	_timeline_trim_original_end = int(clip.get("end", _timeline_trim_original_start + 1))
	_timeline_trim_preview_start = _timeline_trim_original_start
	_timeline_trim_preview_end = _timeline_trim_original_end
	_timeline_trim_card = _timeline_cards.get(index) as Button
	if _timeline_trim_card == null or not is_instance_valid(_timeline_trim_card):
		return
	var handle_name := "LeftTrimHandle" if edge == TimelineTrimEdge.LEFT else "RightTrimHandle"
	_timeline_trim_handle = _timeline_trim_card.get_node_or_null(handle_name) as Control
	if _timeline_trim_handle == null:
		_timeline_trim_handle = handle
	_timeline_trim_previous_positions = _capture_timeline_card_positions()
	_set_timeline_trim_handle_active(_timeline_trim_handle, true)
	if _timeline_overlay != null and is_instance_valid(_timeline_overlay):
		_timeline_overlay.set_trim_preview(
			_timeline_row_for_block(block.block_type),
			_timeline_trim_preview_start,
			_timeline_trim_preview_end
		)

func _on_timeline_card_pressed(block: ScriptBlock) -> void:
	if Time.get_ticks_msec() < _timeline_click_suppressed_until_msec:
		return
	var index := script_blocks.find(block)
	if index < 0:
		return
	_select_test_block(index)

func _on_timeline_card_gui_input(event: InputEvent, block: ScriptBlock, card: Button) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_RIGHT or not mouse_event.pressed:
		return
	card.accept_event()
	_open_timeline_context_menu(block)

func _open_timeline_context_menu(block: ScriptBlock) -> void:
	if is_previewing or _timeline_pan_active or _timeline_trim_active or not script_blocks.has(block):
		return
	_commit_active_property_editor()
	var index := script_blocks.find(block)
	if index < 0:
		return
	_select_test_block(index)
	_timeline_context_block = block
	var paste_index := _timeline_context_menu.get_item_index(TimelineContextAction.PASTE)
	if paste_index >= 0:
		_timeline_context_menu.set_item_disabled(paste_index, _timeline_clipboard.is_empty())
	_timeline_context_menu.position = Vector2i(get_viewport().get_mouse_position()) + Vector2i(4, 4)
	_timeline_context_menu.popup()

func _on_timeline_context_action(action_id: int) -> void:
	var target := _timeline_context_block
	if is_previewing or _timeline_trim_active or target == null or not script_blocks.has(target):
		_timeline_context_block = null
		return
	_commit_active_property_editor()
	if not script_blocks.has(target):
		_timeline_context_block = null
		return
	match action_id:
		TimelineContextAction.ADD_DIALOG_LEFT:
			_insert_dialog_beside_timeline_block(target, true)
		TimelineContextAction.ADD_DIALOG_RIGHT:
			_insert_dialog_beside_timeline_block(target, false)
		TimelineContextAction.COPY:
			_copy_timeline_block(target)
		TimelineContextAction.PASTE:
			_paste_timeline_block_after(target)
		TimelineContextAction.DELETE:
			_delete_test_block_animated(target)
	_timeline_context_block = null

func _insert_dialog_beside_timeline_block(target: ScriptBlock, insert_left: bool) -> void:
	var column := _timeline_column_for_block(target)
	if column < 0:
		return
	var insert_index := (
		_timeline_first_script_index_in_column(column)
		if insert_left
		else _timeline_script_index_after_column_anchor(column)
	)
	_insert_test_block_animated(
		BlockType.DIALOG,
		{"speaker": "", "text": ""},
		"在%s侧添加对话" % ("左" if insert_left else "右"),
		insert_index,
		Vector2.ZERO,
		false
	)

func _timeline_first_script_index_in_column(column: int) -> int:
	var layout := _timeline_layout if not _timeline_layout.is_empty() else _build_timeline_layout()
	var column_by_id := layout.get("column_by_id", {}) as Dictionary
	for index in range(script_blocks.size()):
		var block := script_blocks[index] as ScriptBlock
		if block != null and int(column_by_id.get(block.get_instance_id(), -1)) == column:
			return index
	return script_blocks.size()

func _timeline_script_index_after_column_anchor(column: int) -> int:
	var layout := _timeline_layout if not _timeline_layout.is_empty() else _build_timeline_layout()
	var anchor_index_by_column := layout.get("anchor_index_by_column", {}) as Dictionary
	if anchor_index_by_column.has(column):
		return int(anchor_index_by_column[column]) + 1
	var column_by_id := layout.get("column_by_id", {}) as Dictionary
	var last_index := -1
	for index in range(script_blocks.size()):
		var block := script_blocks[index] as ScriptBlock
		if block != null and int(column_by_id.get(block.get_instance_id(), -1)) == column:
			last_index = index
	return last_index + 1 if last_index >= 0 else script_blocks.size()

func _copy_timeline_block(block: ScriptBlock) -> void:
	var copied_type := int(block.block_type)
	var copied_params := block.params.duplicate(true)
	if copied_type == BlockType.TEXT_ONLY:
		copied_type = BlockType.DIALOG
		copied_params["speaker"] = _sanitize_dialog_speaker(str(copied_params.get("speaker", "")))
	_timeline_clipboard = {
		"schema": 1,
		"block_type": copied_type,
		"params": copied_params,
	}
	if _is_timeline_persistent_type(block.block_type):
		var clip := _timeline_clip_for_block(block)
		if not clip.is_empty():
			_timeline_clipboard["clip_track"] = _timeline_track_for_block_type(block.block_type)
			_timeline_clipboard["clip_length"] = maxi(1, int(clip.get("end", 1)) - int(clip.get("start", 0)))
			var terminal := clip.get("end_terminal") as ScriptBlock
			if terminal != null:
				_timeline_clipboard["terminal_type"] = int(terminal.block_type)
				_timeline_clipboard["terminal_params"] = terminal.params.duplicate(true)

func _paste_timeline_block_after(target: ScriptBlock) -> void:
	if _timeline_clipboard.is_empty() or not script_blocks.has(target):
		return
	var copied_type := int(_timeline_clipboard.get("block_type", -1))
	var params_any: Variant = _timeline_clipboard.get("params", {})
	if copied_type < 0 or typeof(params_any) != TYPE_DICTIONARY:
		return
	var insert_index := script_blocks.find(target) + 1
	if copied_type in [BlockType.TEXT_ONLY, BlockType.DIALOG]:
		copied_type = BlockType.DIALOG
		insert_index = _timeline_script_index_after_column_anchor(_timeline_column_for_block(target))
	var copied_params := (params_any as Dictionary).duplicate(true)
	var clip_track := str(_timeline_clipboard.get("clip_track", ""))
	if not clip_track.is_empty() and _is_timeline_persistent_type(copied_type):
		var clip_length := maxi(1, int(_timeline_clipboard.get("clip_length", 1)))
		var desired_start := _timeline_column_for_block(target) + 1
		if _is_timeline_persistent_type(target.block_type):
			var target_clip := _timeline_clip_for_block(target)
			if not target_clip.is_empty():
				desired_start = int(target_clip.get("end", desired_start))
		var available_start := _find_available_timeline_clip_start(clip_track, desired_start, clip_length)
		if available_start < 0:
			_notice_dialog.dialog_text = "目标右侧没有足够的空白剧情步可粘贴该范围。"
			_notice_dialog.popup_centered(Vector2i(460, 150))
			return
		_insert_timeline_clip_animated(
			clip_track,
			copied_type,
			copied_params,
			available_start,
			available_start + clip_length,
			"粘贴%s范围" % _get_block_type_name(copied_type as BlockType),
			Vector2.ZERO,
			int(_timeline_clipboard.get("terminal_type", -1)),
			(_timeline_clipboard.get("terminal_params", {}) as Dictionary).duplicate(true)
		)
		return
	_insert_test_block_animated(
		copied_type,
		copied_params,
		"粘贴%s" % _get_block_type_name(copied_type as BlockType),
		insert_index,
		Vector2.ZERO,
		false
	)

func _find_available_timeline_clip_start(track: String, desired_start: int, duration: int) -> int:
	var anchor_count := _timeline_anchor_count()
	duration = maxi(1, duration)
	var maximum_start := anchor_count - duration
	if duration > anchor_count or desired_start < 0 or desired_start > maximum_start:
		return -1
	for start in range(desired_start, maximum_start + 1):
		if _timeline_range_is_available(track, start, start + duration):
			return start
	return -1

func _delete_test_block_animated(block: ScriptBlock) -> void:
	_commit_active_property_editor()
	var deleted_index := script_blocks.find(block)
	if deleted_index < 0:
		return
	if _is_timeline_persistent_type(block.block_type):
		_delete_timeline_clip_animated(block, deleted_index)
		return
	var previous_positions := _capture_timeline_card_positions()
	var deleted_name := _get_block_type_name(block.block_type)
	var merged_dialogue_step := _is_timeline_anchor_type(block.block_type)
	var deleted_column := _timeline_column_for_block(block) if merged_dialogue_step else -1
	var background_clips: Array[Dictionary] = []
	var music_clips: Array[Dictionary] = []
	if merged_dialogue_step:
		background_clips = _timeline_track_clips("background")
		music_clips = _timeline_track_clips("music")
	script_blocks.remove_at(deleted_index)
	if merged_dialogue_step:
		_rewrite_timeline_track_after_anchor_deletion("background", background_clips, deleted_column)
		_rewrite_timeline_track_after_anchor_deletion("music", music_clips, deleted_column)
	if is_instance_valid(block.ui_node):
		block.ui_node.queue_free()
	selected_block = null
	_selected_test_index = -1
	_rebuild_script_sequence_ui()
	_save_project()
	_validate_all_blocks()
	_save_state_label.text = "已保存"
	_add_history(
		"删除%s并合并剧情步" % deleted_name
		if merged_dialogue_step
		else "删除%s" % deleted_name
	)
	_rebuild_timeline()
	_refresh_validation_badge()
	if script_blocks.is_empty():
		_refresh_property_panel()
	else:
		_select_test_block(mini(deleted_index, script_blocks.size() - 1))
	_animate_timeline_relayout(previous_positions, null, Vector2.ZERO, false)

func _rewrite_timeline_track_after_anchor_deletion(track: String, clips: Array[Dictionary], deleted_column: int) -> void:
	var remaining: Array[Dictionary] = []
	for clip in clips:
		# 异常旧数据保持原样并继续显示兼容提示；这里只变换删除前有效的范围。
		if not bool(clip.get("editable", false)):
			continue
		var start := int(clip.get("start", 0))
		var end := int(clip.get("end", start))
		if start > deleted_column:
			start -= 1
		if end > deleted_column:
			end -= 1
		var start_block := clip.get("start_block") as ScriptBlock
		var terminal := clip.get("end_terminal") as ScriptBlock
		if end <= start:
			if start_block != null:
				script_blocks.erase(start_block)
			if terminal != null:
				script_blocks.erase(terminal)
			continue
		clip["start"] = start
		clip["end"] = end
		clip["editable"] = true
		remaining.append(clip)
	_rewrite_timeline_track_clips(track, remaining)

func _delete_timeline_clip_animated(block: ScriptBlock, deleted_index: int) -> void:
	var track := _timeline_track_for_block_type(block.block_type)
	var clips := _timeline_track_clips(track)
	var clip_index := -1
	var terminal: ScriptBlock = null
	for index in range(clips.size()):
		if clips[index].get("start_block") == block:
			clip_index = index
			terminal = clips[index].get("end_terminal") as ScriptBlock
			break
	if clip_index < 0:
		return
	var previous_positions := _capture_timeline_card_positions()
	script_blocks.erase(block)
	if terminal != null:
		script_blocks.erase(terminal)
	clips.remove_at(clip_index)
	_rewrite_timeline_track_clips(track, clips)
	var selection: ScriptBlock = null
	if not clips.is_empty():
		selection = clips[mini(clip_index, clips.size() - 1)].get("start_block") as ScriptBlock
	elif not script_blocks.is_empty():
		selection = script_blocks[mini(deleted_index, script_blocks.size() - 1)] as ScriptBlock
	_finalize_timeline_clip_transaction(
		selection,
		"删除%s范围" % _get_block_type_name(block.block_type),
		previous_positions
	)

func _timeline_row_for_block(block_type: int) -> int:
	match block_type:
		BlockType.TEXT_ONLY, BlockType.DIALOG:
			return 0
		BlockType.SHOW_CHARACTER_1, BlockType.HIDE_CHARACTER_1, BlockType.EXPRESSION, BlockType.MOVE_CHARACTER_1_LEFT, BlockType.CHANGE_EXPRESSION_1, BlockType.CHARACTER_LIGHT_1, BlockType.CHARACTER_DARK_1, BlockType.HIDE_ALL_CHARACTERS:
			return 1
		BlockType.SHOW_CHARACTER_2, BlockType.HIDE_CHARACTER_2, BlockType.MOVE_CHARACTER_2_LEFT, BlockType.CHANGE_EXPRESSION_2, BlockType.CHARACTER_LIGHT_2, BlockType.CHARACTER_DARK_2:
			return 2
		BlockType.SHOW_CHARACTER_3, BlockType.HIDE_CHARACTER_3, BlockType.MOVE_CHARACTER_3_LEFT, BlockType.CHANGE_EXPRESSION_3, BlockType.CHARACTER_LIGHT_3, BlockType.CHARACTER_DARK_3:
			return 2
		BlockType.BACKGROUND, BlockType.SHOW_BACKGROUND, BlockType.HIDE_BACKGROUND, BlockType.HIDE_BACKGROUND_FADE:
			return 3
		BlockType.MUSIC, BlockType.CHANGE_MUSIC, BlockType.STOP_MUSIC:
			return 4
	return 0

func _is_role_three_type(block_type: int) -> bool:
	return block_type in [
		BlockType.SHOW_CHARACTER_3,
		BlockType.HIDE_CHARACTER_3,
		BlockType.MOVE_CHARACTER_3_LEFT,
		BlockType.CHANGE_EXPRESSION_3,
		BlockType.CHARACTER_LIGHT_3,
		BlockType.CHARACTER_DARK_3,
	]

func _timeline_card_text(_index: int, block: ScriptBlock) -> String:
	if block.block_type in [BlockType.TEXT_ONLY, BlockType.DIALOG]:
		var speaker := _sanitize_dialog_speaker(str(block.params.get("speaker", "")))
		var content := str(block.params.get("text", "")).strip_edges().replace("\n", " ").replace("\r", " ")
		if content.is_empty():
			content = "未填写内容"
		return content if speaker.is_empty() else "%s · %s" % [speaker, content]
	if block.block_type in [BlockType.MUSIC, BlockType.CHANGE_MUSIC]:
		var music_name := str(block.params.get("music_path", "")).get_file().get_basename()
		return "%s · %s" % ["切换" if block.block_type == BlockType.CHANGE_MUSIC else "播放", music_name]
	if block.block_type in [BlockType.BACKGROUND, BlockType.SHOW_BACKGROUND]:
		var background_name := str(block.params.get("background_path", "")).get_file().get_basename()
		return "背景 · %s" % background_name
	var short_name := _get_block_type_name(block.block_type)
	if _is_role_three_type(block.block_type):
		short_name = "兼容·" + short_name
	return short_name

func _track_name_for_row(row: int) -> String:
	return ["对话", "角色1", "角色2", "背景", "音乐"][row]

func _on_timeline_add_pressed(row: int) -> void:
	if row != 0 or is_previewing:
		return
	_append_test_block(BlockType.DIALOG, {"speaker": "", "text": ""}, "添加对话")

func _select_test_block(index: int) -> void:
	if index < 0 or index >= script_blocks.size() or is_previewing:
		return
	_commit_active_property_editor()
	_selected_test_index = index
	var block: ScriptBlock = script_blocks[index]
	_on_block_clicked(block)
	for card_index_any in _timeline_cards.keys():
		var card_index := int(card_index_any)
		var card := _timeline_cards[card_index] as Button
		if card:
			_configure_timeline_button(card, card_index == index, bool(card.get_meta("compatibility_warning", false)))
	if _timeline_overlay != null and is_instance_valid(_timeline_overlay):
		_timeline_overlay.set_playhead(_timeline_column_for_index(index))
	_refresh_property_panel()

func _refresh_property_panel() -> void:
	if _property_content == null:
		return
	_clear_active_property_editor()
	_clear_beta_children(_property_content)
	if _selected_test_index < 0 or _selected_test_index >= script_blocks.size():
		var empty := Label.new()
		empty.text = "选择时间线事件后显示属性"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
		_property_content.add_child(empty)
		return

	var block: ScriptBlock = script_blocks[_selected_test_index]
	_add_readonly_property("类型", _get_block_type_name(block.block_type))
	if _is_timeline_persistent_type(block.block_type):
		var clip := _timeline_clip_for_block(block)
		if not clip.is_empty():
			var start := int(clip.get("start", 0))
			var end := int(clip.get("end", start))
			if bool(clip.get("editable", false)):
				_add_readonly_property("覆盖范围", "对话 %d–%d（%d 格）" % [start + 1, end, end - start])
			else:
				_add_readonly_property("范围状态", "首尾重合；实际会立即开始并停止，请删除后重新拖入")

	var specs := _property_specs_for_block(block)
	if specs.is_empty():
		var hint := Label.new()
		hint.text = "此事件无需额外属性"
		hint.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
		_property_content.add_child(hint)
		return
	for spec_any in specs:
		var spec := spec_any as Dictionary
		_add_editable_property(block, str(spec.get("key", "")), str(spec.get("label", "")), bool(spec.get("multiline", false)))

func _property_specs_for_block(block: ScriptBlock) -> Array:
	match block.block_type:
		BlockType.TEXT_ONLY, BlockType.DIALOG:
			return [
				{"key": "speaker", "label": "说话人"},
				{"key": "text", "label": "内容", "multiline": true},
			]
		BlockType.SHOW_CHARACTER_1, BlockType.SHOW_CHARACTER_2, BlockType.SHOW_CHARACTER_3:
			return [
				{"key": "character_name", "label": "角色"},
				{"key": "expression", "label": "表情"},
				{"key": "x_position", "label": "位置"},
			]
		BlockType.MOVE_CHARACTER_1_LEFT, BlockType.MOVE_CHARACTER_2_LEFT, BlockType.MOVE_CHARACTER_3_LEFT:
			return [
				{"key": "to_xalign", "label": "目标位置"},
				{"key": "duration", "label": "持续时间"},
				{"key": "expression", "label": "表情"},
			]
		BlockType.EXPRESSION, BlockType.CHANGE_EXPRESSION_1, BlockType.CHANGE_EXPRESSION_2, BlockType.CHANGE_EXPRESSION_3:
			return [{"key": "expression", "label": "表情"}]
		BlockType.CHARACTER_LIGHT_1, BlockType.CHARACTER_LIGHT_2, BlockType.CHARACTER_LIGHT_3:
			return [
				{"key": "duration", "label": "持续时间"},
				{"key": "expression", "label": "表情"},
			]
		BlockType.BACKGROUND, BlockType.SHOW_BACKGROUND:
			return [
				{"key": "background_path", "label": "背景"},
				{"key": "fade_time", "label": "渐变时间"},
			]
		BlockType.MUSIC, BlockType.CHANGE_MUSIC:
			return [{"key": "music_path", "label": "音乐"}]
	return []

func _add_readonly_property(label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_property_content.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(68, 34)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	row.add_child(label)
	var value := Label.new()
	value.text = value_text
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.add_theme_color_override("font_color", COLOR_TEXT)
	row.add_child(value)
	_property_content.add_child(_make_separator())

func _add_editable_property(block: ScriptBlock, key: String, label_text: String, multiline: bool) -> void:
	var label := Label.new()
	label.text = label_text
	label.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	label.add_theme_font_size_override("font_size", 13)
	_property_content.add_child(label)
	var value: Variant = block.params.get(key, "")
	if multiline:
		var text_edit := TextEdit.new()
		text_edit.text = str(value)
		text_edit.placeholder_text = "输入对话内容" if key == "text" and block.block_type in [BlockType.TEXT_ONLY, BlockType.DIALOG] else ""
		text_edit.custom_minimum_size = Vector2(0, 72)
		text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		text_edit.add_theme_color_override("font_color", COLOR_TEXT)
		text_edit.add_theme_stylebox_override("normal", _make_style(COLOR_INPUT, COLOR_LINE, 4))
		text_edit.add_theme_stylebox_override("focus", _make_style(COLOR_INPUT, COLOR_CYAN, 4))
		text_edit.focus_entered.connect(_on_property_focus_entered.bind(text_edit, block, key, label_text, "text"))
		text_edit.focus_exited.connect(_on_property_focus_exited.bind(text_edit, block, key, label_text, "text"))
		_property_content.add_child(text_edit)
	elif _is_numeric_property(key, value):
		var spin_box := SpinBox.new()
		spin_box.custom_minimum_size = Vector2(0, 34)
		spin_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_configure_numeric_property(spin_box, key, value)
		var spin_line_edit := spin_box.get_line_edit()
		_configure_line_edit(spin_line_edit)
		spin_line_edit.focus_entered.connect(_on_property_focus_entered.bind(spin_box, block, key, label_text, "number"))
		spin_line_edit.focus_exited.connect(_on_property_focus_exited.bind(spin_box, block, key, label_text, "number"))
		spin_box.value_changed.connect(_on_numeric_property_value_changed.bind(spin_box, block, key, label_text))
		_property_content.add_child(spin_box)
	else:
		var line_edit := LineEdit.new()
		line_edit.text = str(value)
		if key == "speaker" and block.block_type in [BlockType.TEXT_ONLY, BlockType.DIALOG]:
			line_edit.placeholder_text = "留空则使用纯文本样式"
			line_edit.max_length = ScriptBlock.SPEAKER_MAX_LENGTH
		line_edit.custom_minimum_size = Vector2(0, 34)
		_configure_line_edit(line_edit)
		line_edit.focus_entered.connect(_on_property_focus_entered.bind(line_edit, block, key, label_text, "text"))
		line_edit.focus_exited.connect(_on_property_focus_exited.bind(line_edit, block, key, label_text, "text"))
		line_edit.text_submitted.connect(_on_property_text_submitted.bind(line_edit))
		_property_content.add_child(line_edit)
	_property_content.add_child(_make_separator())

func _is_numeric_property(key: String, value: Variant) -> bool:
	return typeof(value) in [TYPE_FLOAT, TYPE_INT] or key in ["x_position", "to_xalign", "duration", "fade_time"]

func _configure_numeric_property(spin_box: SpinBox, key: String, value: Variant) -> void:
	spin_box.allow_greater = false
	spin_box.allow_lesser = false
	spin_box.suffix = ""
	match key:
		"x_position":
			spin_box.min_value = 0.0
			spin_box.max_value = 1.0
			spin_box.step = 0.01
		"to_xalign":
			spin_box.min_value = -1000.0
			spin_box.max_value = 1000.0
			spin_box.step = 0.01
		"duration", "fade_time":
			spin_box.min_value = 0.0
			spin_box.max_value = 86400.0
			spin_box.step = 0.05
		_:
			spin_box.min_value = -100000.0
			spin_box.max_value = 100000.0
			spin_box.step = 1.0 if typeof(value) == TYPE_INT else 0.01
	spin_box.value = float(value) if str(value).is_valid_float() else spin_box.min_value

func _on_property_focus_entered(control: Control, block: ScriptBlock, key: String, label_text: String, kind: String) -> void:
	if _active_property_control != null and _active_property_control != control:
		_commit_active_property_editor()
	_active_property_control = control
	_active_property_block = block
	_active_property_key = key
	_active_property_label = label_text
	_active_property_kind = kind
	if control is LineEdit:
		control.set_meta("initial_text", (control as LineEdit).text)
	elif control is TextEdit:
		control.set_meta("initial_text", (control as TextEdit).text)
	elif control is SpinBox:
		control.set_meta("initial_value", (control as SpinBox).value)
	_save_state_label.text = "编辑中"

func _on_numeric_property_value_changed(_value: float, spin_box: SpinBox, block: ScriptBlock, key: String, label_text: String) -> void:
	if _active_property_control != spin_box:
		if _active_property_control != null:
			_commit_active_property_editor()
		_active_property_control = spin_box
		_active_property_block = block
		_active_property_key = key
		_active_property_label = label_text
		_active_property_kind = "number"
		spin_box.set_meta("initial_value", block.params.get(key, spin_box.value))
	_save_state_label.text = "编辑中"

func _on_property_focus_exited(control: Control, block: ScriptBlock, key: String, label_text: String, kind: String) -> void:
	if kind == "number" and control is SpinBox:
		_commit_property_number(control as SpinBox, block, key, label_text)
	else:
		_commit_property_text(control, block, key, label_text)
	_clear_active_property_editor(control)

func _on_property_text_submitted(_submitted_text: String, line_edit: LineEdit) -> void:
	line_edit.release_focus()

func _commit_property_text(control: Control, block: ScriptBlock, key: String, label_text: String) -> void:
	if block == null or not script_blocks.has(block):
		return
	var text_value := ""
	if control is LineEdit:
		text_value = (control as LineEdit).text
	elif control is TextEdit:
		text_value = (control as TextEdit).text
	var original_text := str(control.get_meta("initial_text", str(block.params.get(key, ""))))
	if text_value == original_text:
		_save_state_label.text = "已保存"
		return
	var old_value: Variant = block.params.get(key, "")
	var new_value: Variant = text_value
	if key == "speaker" and block.block_type in [BlockType.TEXT_ONLY, BlockType.DIALOG]:
		new_value = _sanitize_dialog_speaker(text_value)
		text_value = str(new_value)
		if control is LineEdit and (control as LineEdit).text != text_value:
			(control as LineEdit).text = text_value
	if typeof(old_value) == TYPE_BOOL:
		new_value = text_value.to_lower() in ["true", "1", "是", "开启"]
	block.params[key] = new_value
	_finish_property_commit(control, block, key, label_text, text_value)

func _commit_property_number(spin_box: SpinBox, block: ScriptBlock, key: String, label_text: String) -> void:
	if block == null or not script_blocks.has(block):
		return
	var initial_value := float(spin_box.get_meta("initial_value", block.params.get(key, 0.0)))
	if is_equal_approx(initial_value, spin_box.value):
		_save_state_label.text = "已保存"
		return
	var old_value: Variant = block.params.get(key, 0.0)
	block.params[key] = int(round(spin_box.value)) if typeof(old_value) == TYPE_INT else spin_box.value
	spin_box.set_meta("initial_value", spin_box.value)
	_finish_property_commit(spin_box, block, key, label_text, str(spin_box.value))

func _finish_property_commit(control: Control, _block: ScriptBlock, _key: String, label_text: String, committed_text: String) -> void:
	_save_state_label.text = "保存中"
	_save_project()
	_validate_all_blocks()
	_save_state_label.text = "已保存"
	if control is LineEdit or control is TextEdit:
		control.set_meta("initial_text", committed_text)
	_add_history("修改%s" % label_text)
	_rebuild_timeline()
	_refresh_validation_badge()

func _commit_active_property_editor() -> void:
	if _active_property_control == null or not is_instance_valid(_active_property_control):
		_clear_active_property_editor()
		return
	var control_keeps_focus := _active_property_control.has_focus()
	if _active_property_control is SpinBox:
		control_keeps_focus = (_active_property_control as SpinBox).get_line_edit().has_focus()
	if _active_property_kind == "number" and _active_property_control is SpinBox:
		_commit_property_number(
			_active_property_control as SpinBox,
			_active_property_block,
			_active_property_key,
			_active_property_label
		)
	else:
		_commit_property_text(
			_active_property_control,
			_active_property_block,
			_active_property_key,
			_active_property_label
		)
	if not control_keeps_focus:
		_clear_active_property_editor()

func _clear_active_property_editor(control: Control = null) -> void:
	if control != null and control != _active_property_control:
		return
	_active_property_control = null
	_active_property_block = null
	_active_property_key = ""
	_active_property_label = ""
	_active_property_kind = ""

func _make_separator() -> HSeparator:
	var separator := HSeparator.new()
	separator.add_theme_stylebox_override("separator", _line_style())
	return separator

func _add_history(text: String) -> void:
	_history_entries.push_front({
		"time": Time.get_time_string_from_system(),
		"text": text,
	})
	if _history_entries.size() > 30:
		_history_entries.resize(30)
	_refresh_history()

func _refresh_history() -> void:
	if _history_content == null:
		return
	_clear_beta_children(_history_content)
	if _history_entries.is_empty():
		var empty := Label.new()
		empty.text = "本次会话还没有编辑记录"
		empty.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
		_history_content.add_child(empty)
		return
	for index in range(_history_entries.size()):
		var entry := _history_entries[index]
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 42)
		row.add_theme_constant_override("separation", 10)
		if index == 0:
			var marker := ColorRect.new()
			marker.color = COLOR_CYAN
			marker.custom_minimum_size = Vector2(2, 0)
			row.add_child(marker)
		var time_label := Label.new()
		time_label.text = str(entry.get("time", ""))
		time_label.custom_minimum_size = Vector2(56, 0)
		time_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		time_label.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
		time_label.add_theme_font_size_override("font_size", 12)
		row.add_child(time_label)
		var text_label := Label.new()
		text_label.text = str(entry.get("text", ""))
		text_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text_label.clip_text = true
		text_label.add_theme_color_override("font_color", COLOR_TEXT)
		text_label.add_theme_font_size_override("font_size", 13)
		row.add_child(text_label)
		_history_content.add_child(row)
		_history_content.add_child(_make_separator())

func _refresh_validation_badge() -> void:
	if _validation_button == null:
		return
	_validate_all_blocks()
	var issue_count := 0
	for block in script_blocks:
		if block.has_error:
			issue_count += 1
		if _is_role_three_type(block.block_type):
			issue_count += 1
		if _has_zero_length_timeline_range(block):
			issue_count += 1
	_validation_button.text = str(issue_count)
	_validation_button.tooltip_text = "发现%d个校验或兼容问题" % issue_count if issue_count > 0 else "没有校验问题"
	_configure_validation_button(_validation_button, issue_count > 0)
	_test_run_button.disabled = has_validation_errors

func _show_validation_popup() -> void:
	_commit_active_property_editor()
	_refresh_validation_badge()
	_clear_beta_children(_validation_list)
	var issue_count := 0
	for index in range(script_blocks.size()):
		var block: ScriptBlock = script_blocks[index]
		if block.has_error:
			_add_validation_issue(index, block.error_message, true)
			issue_count += 1
		if _is_role_three_type(block.block_type):
			_add_validation_issue(index, "角色3事件在双角色时间线中以兼容标记显示", false)
			issue_count += 1
		if _has_zero_length_timeline_range(block):
			_add_validation_issue(index, "范围首尾重合，实际会立即开始并停止；请删除后重新拖入", false)
			issue_count += 1
	if issue_count == 0:
		var ok := Label.new()
		ok.text = "没有发现问题"
		ok.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ok.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
		_validation_list.add_child(ok)
	_validation_popup.popup_centered(Vector2i(440, 320))

func _has_zero_length_timeline_range(block: ScriptBlock) -> bool:
	if block == null or not _is_timeline_persistent_type(block.block_type):
		return false
	var clip := _timeline_clip_for_block(block)
	return not clip.is_empty() and not bool(clip.get("editable", false))

func _add_validation_issue(index: int, message: String, is_error: bool) -> void:
	var button := Button.new()
	button.text = "第%d块 · %s" % [index + 1, message]
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size = Vector2(390, 44)
	button.add_theme_color_override("font_color", COLOR_DANGER if is_error else Color("d6a94b"))
	button.add_theme_stylebox_override("normal", _make_style(COLOR_INPUT, COLOR_LINE, 4))
	button.add_theme_stylebox_override("hover", _make_style(COLOR_SURFACE_ALT, COLOR_CYAN, 4))
	button.pressed.connect(_on_validation_issue_pressed.bind(index))
	_validation_list.add_child(button)

func _on_validation_issue_pressed(index: int) -> void:
	_validation_popup.hide()
	_select_test_block(index)

func _on_test_run_pressed() -> void:
	_commit_active_property_editor()
	_stop_music_preview()
	_on_run_button_pressed()
	_refresh_validation_badge()

func _show_notice(message: String) -> void:
	_notice_dialog.dialog_text = message
	_notice_dialog.popup_centered(Vector2i(460, 170))

func _clear_beta_children(parent: Node) -> void:
	if parent == null:
		return
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
