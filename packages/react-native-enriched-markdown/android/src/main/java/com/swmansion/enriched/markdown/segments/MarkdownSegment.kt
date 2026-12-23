package com.swmansion.enriched.markdown.segments

import com.swmansion.enriched.markdown.parser.MarkdownASTNode

sealed interface MarkdownSegment {
  data class Text(
    val nodes: List<MarkdownASTNode>,
  ) : MarkdownSegment

  data class Table(
    val node: MarkdownASTNode,
  ) : MarkdownSegment

  data class Math(
    val latex: String,
    val node: MarkdownASTNode,
  ) : MarkdownSegment

  data class CodeBlock(
    val node: MarkdownASTNode,
  ) : MarkdownSegment

  data class Blockquote(
    val node: MarkdownASTNode,
  ) : MarkdownSegment

  data class Video(
    val node: MarkdownASTNode,
  ) : MarkdownSegment

  /** A block a React slot child stands in for (an image or link paragraph, a video or a code block). */
  data class BlockSlot(
    val slotId: String,
    val kind: BlockSlotKind,
  ) : MarkdownSegment
}

const val BLOCK_SLOT_ID_ATTRIBUTE = "blockSlotId"
const val BLOCK_SLOT_KIND_ATTRIBUTE = "blockSlotKind"

/**
 * Whether a quote can render inside the text around it, which lets a selection run through it.
 * Blocks that need a view of their own keep the quote in a container view.
 */
private fun fitsInText(quote: MarkdownASTNode): Boolean =
  quote.children.all { child ->
    child.getAttribute(BLOCK_SLOT_ID_ATTRIBUTE) == null &&
      when (child.type) {
        MarkdownASTNode.NodeType.Table,
        MarkdownASTNode.NodeType.LatexMathDisplay,
        MarkdownASTNode.NodeType.CodeBlock,
        MarkdownASTNode.NodeType.Video,
        MarkdownASTNode.NodeType.Admonition,
        -> false

        MarkdownASTNode.NodeType.Blockquote -> fitsInText(child)

        else -> true
      }
  }

fun splitASTIntoSegments(root: MarkdownASTNode): List<MarkdownSegment> {
  // A quote's own content keeps its nested quotes in views: the container draws only its own bar.
  val isQuoteContent = root.type == MarkdownASTNode.NodeType.Blockquote || root.type == MarkdownASTNode.NodeType.Admonition
  val segments = mutableListOf<MarkdownSegment>()
  val currentTextNodes = mutableListOf<MarkdownASTNode>()

  fun flushTextNodes() {
    if (currentTextNodes.isNotEmpty()) {
      segments.add(MarkdownSegment.Text(currentTextNodes.toList()))
      currentTextNodes.clear()
    }
  }

  for (child in root.children) {
    val slotId = child.getAttribute(BLOCK_SLOT_ID_ATTRIBUTE)
    if (slotId != null) {
      flushTextNodes()
      segments.add(MarkdownSegment.BlockSlot(slotId, BlockSlotKind.fromAttribute(child.getAttribute(BLOCK_SLOT_KIND_ATTRIBUTE))))
      continue
    }
    when (child.type) {
      MarkdownASTNode.NodeType.Table -> {
        flushTextNodes()
        segments.add(MarkdownSegment.Table(child))
      }

      MarkdownASTNode.NodeType.LatexMathDisplay -> {
        flushTextNodes()
        val latex =
          if (child.children.isNotEmpty()) {
            child.children.first().content
          } else {
            child.content
          }
        segments.add(MarkdownSegment.Math(latex, child))
      }

      MarkdownASTNode.NodeType.CodeBlock -> {
        flushTextNodes()
        segments.add(MarkdownSegment.CodeBlock(child))
      }

      MarkdownASTNode.NodeType.Blockquote,
      MarkdownASTNode.NodeType.Admonition,
      -> {
        if (child.type == MarkdownASTNode.NodeType.Blockquote && !isQuoteContent && fitsInText(child)) {
          currentTextNodes.add(child)
        } else {
          flushTextNodes()
          segments.add(MarkdownSegment.Blockquote(child))
        }
      }

      MarkdownASTNode.NodeType.Video -> {
        flushTextNodes()
        segments.add(MarkdownSegment.Video(child))
      }

      else -> {
        currentTextNodes.add(child)
      }
    }
  }
  flushTextNodes()
  return segments
}
