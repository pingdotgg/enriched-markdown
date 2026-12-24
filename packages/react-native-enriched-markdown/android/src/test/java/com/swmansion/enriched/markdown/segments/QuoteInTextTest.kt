package com.swmansion.enriched.markdown.segments

import android.text.SpannableString
import android.text.StaticLayout
import android.text.TextPaint
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.listItem
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import com.swmansion.enriched.markdown.test.TestAstFactory.unorderedList
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** A selection cannot leave the view it started in, so a quote that is only text shares its neighbors' view. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class QuoteInTextTest {
  @Test
  fun aQuoteOfTextIsInTheSegmentOfTheTextAroundIt() {
    val quote = quote(line("quote"), unorderedList(listItem(line("item"))), quote(line("nested")))

    assertEquals(listOf(MarkdownSegment.Text(listOf(before, quote, after))), split(quote))
  }

  @Test
  fun aQuoteWithABlockInAViewOfItsOwnIsASegment() {
    val blocks =
      listOf(
        MarkdownASTNode(NodeType.CodeBlock, children = listOf(text("code"))),
        MarkdownASTNode(NodeType.Table),
        MarkdownASTNode(NodeType.Paragraph, attributes = mapOf(BLOCK_SLOT_ID_ATTRIBUTE to "slot")),
      )
    for (block in blocks) {
      for (quote in listOf(quote(block), quote(quote(block)), quote(unorderedList(listItem(block))))) {
        assertEquals(MarkdownSegment.Blockquote(quote), split(quote)[1])
      }
    }
  }

  @Test
  fun aNestedQuoteInAQuoteWithItsOwnViewIsASegment() {
    val nested = quote(line("nested"))
    val segments = splitASTIntoSegments(quote(line("quote"), nested))

    assertTrue(segments[1] == MarkdownSegment.Blockquote(nested))
  }

  @Test
  fun onlyTheQuotesOwnMarginIsBelowIt() {
    val style =
      styleConfig(
        blockquote = mapOf("marginBottom" to 20.0),
        elements = mapOf("paragraph" to mapOf("marginBottom" to 8.0)),
      )
    val quoted = render(style, quote(line("one"), line("two")), after)

    for (copy in listOf(quoted, SpannableString(quoted))) {
      val layout = StaticLayout.Builder.obtain(copy, 0, copy.length, TextPaint(), 400).build()
      val lineHeight = layout.getLineBottom(layout.lineCount - 1) - layout.getLineTop(layout.lineCount - 1)
      val quoteBottom = layout.getLineBottom(layout.getLineForOffset(copy.indexOf("two")))
      val afterTop = layout.getLineTop(layout.getLineForOffset(copy.indexOf("after")))
      assertEquals(copy.javaClass.simpleName, 3 * lineHeight + 8 + 20, layout.getLineBottom(layout.lineCount - 1))
      assertEquals(copy.javaClass.simpleName, 20, afterTop - quoteBottom)
    }
  }

  private val before = line("before")
  private val after = line("after")

  private fun line(content: String) = paragraph(text(content))

  private fun quote(vararg children: MarkdownASTNode) = MarkdownASTNode(NodeType.Blockquote, children = children.toList())

  private fun split(quote: MarkdownASTNode) =
    splitASTIntoSegments(MarkdownASTNode(NodeType.Document, children = listOf(before, quote, after)))
}
