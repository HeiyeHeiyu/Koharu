# 第三方声明（找功能目录）

`addons/koharu/content/finder_catalog.json` 与相关找功能文案参考或改写了以下 Godot Engine 官方资料。目录条目每条都在 `sources` 字段记录 4.7-stable 源码位置（`路径:行`）或 `/en/4.7/` 文档链接；参考官方文档改写用途或用法说明的条目带有 `derived_from_docs: true`。

本目录不打包 Godot 官方图标或徽标，也不暗示 Godot 官方对本插件的背书；`purpose` / `how_to` 均为人工改写的原创表述。

## 1. Godot 源码（MIT License）

来源：`https://github.com/godotengine/godot`，tag `4.7-stable`（commit `5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88`）。

用于核对主菜单路径与英文标签、命令与快捷键默认绑定、`EditorDock` 内部类名、编辑器设置键、项目设置键与页签结构、分区 metadata 规则。

License: MIT

Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md).
Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## 2. Godot 官方文档（CC BY 3.0）

来源：`https://docs.godotengine.org/en/4.7/`（含 `tutorials/editor/`、`tutorials/scripting/debug/`、`classes/` 下相关页面）。

页脚署名原文：`© Copyright 2014-present Juan Linietsky, Ariel Manzur and the Godot community (CC BY 3.0).`

License: Creative Commons Attribution 3.0 Unported（CC BY 3.0）

- 许可全文与链接：https://creativecommons.org/licenses/by/3.0/
- 使用方式：目录 `purpose` / `how_to` 参考上述 4.7 文档后**已改写**（非原文照抄），相关条目在 JSON 中标注 `"derived_from_docs": true`；在此按要求注明出处与修改事实。

## 3. Godot 编辑器简体中文翻译（`zh_Hans.po`，MIT）

来源文件：`editor/translations/editor/zh_Hans.po`（位于上述 Godot 4.7-stable 源码仓库内）。

用于核对部分菜单与设置项的官方简体中文名称（如「新建场景」「编辑器设置」「项目设置」「检查器」「命令面板」「颜色预设」等短 UI 标签，未复制整份翻译文件）。

该 PO 文件头部注明其许可与 Godot 源码相同（MIT License），版权归 Godot Engine contributors 及各位译者（译者名单见原文件头部）。MIT 全文与版权行见上文第 1 节。
