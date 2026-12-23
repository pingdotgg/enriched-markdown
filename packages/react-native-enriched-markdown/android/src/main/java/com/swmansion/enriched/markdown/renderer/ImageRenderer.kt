package com.swmansion.enriched.markdown.renderer

import android.text.SpannableStringBuilder
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.utils.text.extensions.isInlineImage
import com.swmansion.enriched.markdown.utils.text.span.SPAN_FLAGS_EXCLUSIVE_EXCLUSIVE

const val IMAGE_OCCURRENCE_ID_ATTRIBUTE = "imageOccurrenceId"

class ImageRenderer : NodeRenderer {
  override fun render(
    node: MarkdownASTNode,
    builder: SpannableStringBuilder,
    onLinkPress: ((String) -> Unit)?,
    onLinkLongPress: ((String) -> Unit)?,
    factory: RendererFactory,
  ) {
    val imageUrl = node.getAttribute("url") ?: return

    val isInline = builder.isInlineImage() || factory.currentParagraph?.isImageRow() == true
    val start = builder.length

    // Append Object Replacement Character as the span anchor
    builder.append("\uFFFC")
    val end = builder.length

    val altText = extractTextFromNode(node)

    val span =
      factory.createImageSpan(
        imageUrl = imageUrl,
        isInline = isInline,
        altText = altText,
        occurrenceId = node.getAttribute(IMAGE_OCCURRENCE_ID_ATTRIBUTE),
      )

    builder.setSpan(
      span,
      start,
      end,
      SPAN_FLAGS_EXCLUSIVE_EXCLUSIVE,
    )

    // Notify factory for external span tracking/collection
    factory.registerImageSpan(span)
  }

  /**
   * Recursively extracts text content from children to use as alt text.
   */
  private fun extractTextFromNode(node: MarkdownASTNode): String {
    val buffer = StringBuilder()
    appendChildText(node, buffer)
    return buffer.toString().trim()
  }

  private fun appendChildText(
    node: MarkdownASTNode,
    buffer: StringBuilder,
  ) {
    node.content.let { buffer.append(it) }
    node.children.forEach { child -> appendChildText(child, buffer) }
  }

  /** Two or more images, linked or not, with only breaks and spaces between: a badge row. */
  private fun MarkdownASTNode.isImageRow(): Boolean {
    var images = 0
    for (child in children) {
      when (child.type) {
        MarkdownASTNode.NodeType.Image -> {
          images++
        }

        MarkdownASTNode.NodeType.Link -> {
          if (child.children.isEmpty() || child.children.any { it.type != MarkdownASTNode.NodeType.Image }) return false
          images += child.children.size
        }

        MarkdownASTNode.NodeType.LineBreak, MarkdownASTNode.NodeType.SoftBreak -> {}

        MarkdownASTNode.NodeType.Text -> {
          if (child.content.isNotBlank()) return false
        }

        else -> {
          return false
        }
      }
    }
    return images >= 2
  }
}
