extends GutTest

const KoharuQuestionCopy := preload("res://addons/koharu/core/koharu_question_copy.gd")

var _copy: KoharuQuestionCopy


func before_each() -> void:
	_copy = KoharuQuestionCopy.new()


func test_quick_questions_are_the_three_common_questions_from_content() -> void:
	assert_eq(
		Array(_copy.quick_questions()),
		["这里为什么是灰的？", "这个是做什么用的？", "为什么改不了？"],
		"exactly the three quick questions ship in content data")


func test_copy_texts_exist_follow_tone_and_come_from_content_data() -> void:
	assert_eq(_copy.saved_toast(), "这个我记下来了，回头一起看。")
	var texts := {
		"placeholder": _copy.input_placeholder(),
		"hint": _copy.hint_text(),
		"save_failed": _copy.save_failed(),
		"saved_toast": _copy.saved_toast(),
	}
	for key: String in texts:
		var text: String = texts[key]
		assert_ne(text, "", "question copy exists for %s" % key)
		assert_false(text.contains("！"), "%s copy never uses exclamation marks" % key)
		for banned: String in ["主人", "您", "让我来帮你"]:
			assert_false(text.contains(banned), "%s copy avoids banned wording" % key)
	for question: String in _copy.quick_questions():
		assert_false(question.contains("！"), "quick question never uses exclamation marks")
	assert_true(FileAccess.file_exists(KoharuQuestionCopy.CONTENT_PATH), "question copy lives in content data")
