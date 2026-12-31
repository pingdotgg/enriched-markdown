package com.swmansion.enriched.markdown.utils.text.view

import android.content.Context
import android.text.Spannable
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import com.swmansion.enriched.markdown.EnrichedMarkdownInternalText
import com.swmansion.enriched.markdown.renderer.Renderer
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.image
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Inline images and links with nothing between them each get the taps that land on them. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class AdjacentImagePressTest {
  private val context = RuntimeEnvironment.getApplication()
  private val pressed = mutableListOf<String>()

  private inner class Host(
    context: Context,
  ) : FrameLayout(context),
    ImagePressHost {
    override val imagePressEnabled = true

    override fun emitOnImagePress(
      url: String,
      altText: String,
    ) {
      pressed.add(url)
    }
  }

  private val view =
    EnrichedMarkdownInternalText(context).also { view ->
      val content = paragraph(text("Icons: "), image(RED), image(BLUE), link(WIKI, text("Wiki")))
      val renderer = Renderer().apply { configure(styleConfig(), context) }
      Host(context).addView(view, ViewGroup.LayoutParams(WIDTH, ViewGroup.LayoutParams.WRAP_CONTENT))
      view.applyStyledText(renderer.renderContent(listOf(content), onLinkPress = { pressed.add(it) }))
      view.measure(
        View.MeasureSpec.makeMeasureSpec(WIDTH, View.MeasureSpec.EXACTLY),
        View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
      )
      view.layout(0, 0, WIDTH, view.measuredHeight)
    }

  /** Taps the character at [offset], [fraction] of the way across it. */
  private fun tap(
    offset: Int,
    fraction: Float,
  ): List<String> {
    val layout = requireNotNull(view.layout)
    val left = layout.getPrimaryHorizontal(offset)
    val x = view.totalPaddingLeft + left + (layout.getPrimaryHorizontal(offset + 1) - left) * fraction
    val y = view.totalPaddingTop + layout.getLineBaseline(0) - 2f
    pressed.clear()
    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
      val event = MotionEvent.obtain(0L, 0L, action, x, y, 0)
      view.movementMethod.onTouchEvent(view, view.text as Spannable, event)
      event.recycle()
    }
    return pressed.toList()
  }

  @Test
  fun aTapGoesToTheImageOrLinkUnderIt() {
    val red = "Icons: ".length
    val taps = listOf(red, red + 1, red + 2).flatMap { listOf(tap(it, 0.25f), tap(it, 0.75f)) }

    assertEquals(listOf(RED, RED, BLUE, BLUE, WIKI, WIKI).map(::listOf), taps)
  }

  private companion object {
    // No loader takes this scheme, so the images keep their placeholder size.
    const val RED = "test://red"
    const val BLUE = "test://blue"
    const val WIKI = "https://example.com/wiki"
    const val WIDTH = 1000
  }
}
