# SPDX-License-Identifier: GPL-3.0-or-later
extends FileDialog
## Localize the engine's embedded picker without changing the current
## language of aircraft names or interpreting paths and filenames as text.
const C=preload("res://carbon.gd")
const DOMAIN:=&"flight_attachment_picker"
const WORDS:={
    "Path:":"路径","Favorites:":"收藏","Recent:":"最近访问","Directories & Files:":"文件夹和文件",
    "Filter:":"筛选","File:":"文件","Name:":"名称","Open":"打开","Cancel":"取消","OK":"确定",
    "All Files (*.*)":"所有文件 (*.*)","All Files":"所有文件",
    "Go to previous folder.":"上一个文件夹","Go to next folder.":"下一个文件夹","Go to parent folder.":"上一级",
    "Refresh files.":"刷新文件","(Un)favorite current folder.":"收藏或取消收藏当前文件夹",
    "Create a new folder.":"新建文件夹","Toggle the visibility of hidden files.":"切换隐藏文件的显示状态",
    "View items as a grid of thumbnails.":"缩略图","View items as a list.":"列表",
    "Toggle the visibility of the filter for file names.":"显示或收起文件筛选","Sort files":"文件排序",
    "Create Folder":"新建文件夹","Could not create folder.":"无法创建文件夹。",
    "Invalid extension, or empty filename.":"文件扩展名无效或文件名为空。"}

func _init()->void:
    if not TranslationServer.has_domain(DOMAIN):
        var domain:=TranslationServer.get_or_add_domain(DOMAIN)
        var words:=Translation.new()
        words.locale="zh_CN"
        for key in WORDS:words.add_message(key,WORDS[key])
        domain.add_translation(words)
        domain.set_locale_override("zh_CN")
    set_translation_domain(DOMAIN)
    theme=C.theme()
    file_mode=FILE_MODE_OPEN_FILES
    title="选择附图"
    filters=PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; 图像文件"])
    _style_filters(get_vbox())
    C.palette_events.changed.connect(_style_actions)
    visibility_changed.connect(func():
        if visible:_style_actions.call_deferred())

func _style_actions()->void:
    if not visible:return
    # FileDialog refreshes its action buttons on popup. Apply sizing after
    # that refresh, keeping the native file filtering and selection logic.
    for control in [get_ok_button(),get_cancel_button()]:
        C.skin(control,"primary" if control==get_ok_button() else "secondary")
        # AcceptDialog clears custom_minimum_size when equalizing its
        # actions. Insets are part of the intrinsic minimum instead.
        for key in ["normal","hover","pressed","disabled"]:
            control.remove_theme_stylebox_override(key)
            var style:=control.get_theme_stylebox(key).duplicate() as StyleBoxFlat
            style.content_margin_left=42.
            style.content_margin_right=42.
            style.content_margin_top=8.
            style.content_margin_bottom=8.
            control.add_theme_stylebox_override(key,style)

func _style_filters(node:Node)->void:
    for item in node.get_children(true):
        if item is OptionButton:
            item.custom_minimum_size.x=323.
            item.add_theme_font_size_override("font_size",15)
        elif item is Container:_style_filters(item)
