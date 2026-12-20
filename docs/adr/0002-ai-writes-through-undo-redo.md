# AI 的每次写入都必须经过 EditorUndoRedoManager

运行时返回的是可回放的操作序列，而不是既成事实；经用户确认后由插件通过 `EditorUndoRedoManager` 落地。这样每一笔 AI 写入都可见、可撤销，「实现后现场讲解并练习」才成立。
