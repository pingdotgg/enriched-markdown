package com.swmansion.enriched.markdown.utils.text.conversion

import android.text.SpannableStringBuilder

// The host gives a line its own direction by opening it with LRM RLM LRM or RLM LRM RLM. Nobody types that,
// so a copy can leave these marks out and keep the ones an author wrote.
private val LINE_MARK = Regex("\u200E\u200F\u200E|\u200F\u200E\u200F")

/** The text from [start] to [end] as it was before the host marked its lines, for copying. */
fun CharSequence.selectionWithoutLineMarks(
  start: Int,
  end: Int,
): SpannableStringBuilder {
  val result = SpannableStringBuilder(this, start, end)
  // A selection can start or end between the marks, so they are looked up in the whole text.
  for (mark in LINE_MARK.findAll(this).toList().asReversed()) {
    val from = maxOf(mark.range.first, start)
    val to = minOf(mark.range.last + 1, end)
    if (from < to) result.delete(from - start, to - start)
  }
  return result
}

fun String.withoutLineMarks(): String = replace(LINE_MARK, "")
