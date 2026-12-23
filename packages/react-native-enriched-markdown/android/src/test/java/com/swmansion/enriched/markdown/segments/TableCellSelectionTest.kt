package com.swmansion.enriched.markdown.segments

import android.app.Activity
import android.content.ClipboardManager
import android.content.Context
import android.os.SystemClock
import android.text.Selection
import android.text.Spannable
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowLooper

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class TableCellSelectionTest {
  private val context: Context get() = RuntimeEnvironment.getApplication()

  @Before
  fun useThisDensity() {
    DisplayMetricsHolder.initDisplayMetrics(context)
  }

  @After
  fun resetDensity() {
    DisplayMetricsHolder.setScreenDisplayMetrics(null)
  }

  @Test
  fun copyingPartOfACellKeepsItsLinksAndReportsTheCopy() {
    val copies = mutableListOf<String>()
    var reported = 0 to 0
    val props =
      DynamicBlockProps().apply {
        copiesLinksAsMarkdown = true
        onSelectionCopy = { copied, _, start, end, _ ->
          copies += copied
          reported = start to end
        }
      }
    val table = tableOnScreen(props)
    val cell = cellTexts(table).last()

    assertTrue(cell.performLongClick())
    assertTrue("a long press starts a selection", cell.hasSelection())
    Selection.setSelection(cell.text as Spannable, 0, "See docs".length)
    assertTrue(cell.onTextContextMenuItem(android.R.id.copy))

    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    val item = clipboard.primaryClip!!.getItemAt(0)
    val copied = item.text.toString()
    assertEquals("See [docs](https://example.com)", copied)
    assertEquals(listOf(copied), copies)
    assertEquals("See docs", table.renderedText.substring(reported.first, reported.second))
  }

  @Test
  fun aCellThatChangesWhileSelectedCanBeSelectedAgain() {
    val table = tableOnScreen(DynamicBlockProps())
    val cell = cellTexts(table).last()
    assertTrue(cell.performLongClick())

    table.applyTableNode(table(text("Read the docs")))
    ShadowLooper.idleMainLooper()

    assertEquals("Read the docs", cell.text.toString())
    assertFalse("new text ends the selection", cell.hasSelection())
    assertTrue(cell.performLongClick())
    assertTrue("a long press selects in the new text", cell.hasSelection())
  }

  @Test
  fun aLongPressBesideTheTextSelectsTheNearestWord() {
    val text = cellTexts(tableOnScreen(DynamicBlockProps())).last()
    val cell = text.parent as View
    val x = cell.width - 1f
    val y = cell.height - 1f
    val now = SystemClock.uptimeMillis()

    cell.dispatchTouchEvent(MotionEvent.obtain(now, now, MotionEvent.ACTION_DOWN, x, y, 0))
    assertTrue(cell.performLongClick())
    cell.dispatchTouchEvent(MotionEvent.obtain(now, now, MotionEvent.ACTION_UP, x, y, 0))
    ShadowLooper.idleMainLooper()

    assertEquals("first", text.text.substring(text.selectionStart, text.selectionEnd))
  }

  private fun tableOnScreen(props: DynamicBlockProps): TableContainerView {
    val activity =
      Robolectric
        .buildActivity(Activity::class.java)
        .setup()
        .visible()
        .get()
    val view = TableContainerView(activity, StyleConfig(MarkdownRenderTestSupport.exportStyleMap(), activity, false, 0f))
    view.dynamicProps = props
    activity.setContentView(FrameLayout(activity).apply { addView(view) })
    view.applyTableNode(table(text("See "), link("https://example.com", text("docs")), text(" first")))
    ShadowLooper.idleMainLooper()
    return view
  }

  private fun table(vararg cell: MarkdownASTNode) =
    MarkdownASTNode(
      NodeType.Table,
      children =
        listOf(
          section(NodeType.TableHead, NodeType.TableHeaderCell, text("Name")),
          section(NodeType.TableBody, NodeType.TableCell, *cell),
        ),
    )

  private fun section(
    type: NodeType,
    cellType: NodeType,
    vararg content: MarkdownASTNode,
  ) = MarkdownASTNode(
    type,
    children = listOf(MarkdownASTNode(NodeType.TableRow, children = listOf(MarkdownASTNode(cellType, children = content.toList())))),
  )

  private fun cellTexts(view: View): List<TextView> =
    when (view) {
      is TextView -> listOf(view)
      is ViewGroup -> (0 until view.childCount).flatMap { cellTexts(view.getChildAt(it)) }
      else -> emptyList()
    }
}
