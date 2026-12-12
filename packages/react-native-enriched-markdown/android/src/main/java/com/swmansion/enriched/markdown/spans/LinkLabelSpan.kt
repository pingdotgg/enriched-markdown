package com.swmansion.enriched.markdown.spans

import android.text.SpannableStringBuilder
import android.text.Spanned

/** Display-only text; its authored contents, spans and destination survive selection and export. */
class LinkLabelSpan(
  val label: String,
  val source: Spanned,
) {
  val accessibilityText: String
    get() = if (label == source.toString()) label else "$label, $source"
}

/** Restores a selection before it leaves the view, including a selection cut through a label. */
internal fun authoredLinkText(
  text: CharSequence,
  start: Int = 0,
  end: Int = text.length,
): SpannableStringBuilder {
  val selected = SpannableStringBuilder(text, start, end)
  val labels = selected.getSpans(0, selected.length, LinkLabelSpan::class.java)
  for (label in labels.sortedByDescending { selected.getSpanStart(it) }) {
    val from = selected.getSpanStart(label)
    val to = selected.getSpanEnd(label)
    // Presentation spans must not escape into HTML or affect the restored source's metrics.
    for (icon in selected.getSpans(from, to, LinkIconSpan::class.java)) selected.removeSpan(icon)
    selected.removeSpan(label)
    val source = SpannableStringBuilder(label.source)
    // A shared paragraph TextSpan can also cover surrounding text. Let replace adjust that
    // existing span instead of moving the same object onto only the restored reference.
    for (span in source.getSpans(0, source.length, Any::class.java)) {
      val existingStart = selected.getSpanStart(span)
      if (existingStart >= 0 && (existingStart < from || selected.getSpanEnd(span) > to)) source.removeSpan(span)
    }
    selected.replace(from, to, source)
  }
  return selected
}
