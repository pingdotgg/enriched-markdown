#import "HeadingRenderer.h"
#import "ENRMLinkPillText.h"
#import "FontUtils.h"
#import "ParagraphStyleUtils.h"
#import "RenderContext.h"
#import "RendererFactory.h"
#import "RuntimeKeys.h"
#import "StyleConfig.h"

// Lightweight struct to hold style data without object overhead
typedef struct {
  __unsafe_unretained UIFont *font;
  __unsafe_unretained RCTUIColor *color;
  CGFloat marginTop;
  CGFloat marginBottom;
  CGFloat lineHeight;
  NSTextAlignment textAlign;
} HeadingStyle;

static NSString *const kHeadingTypes[] = {nil,          @"heading-1", @"heading-2", @"heading-3",
                                          @"heading-4", @"heading-5", @"heading-6"};

@implementation HeadingRenderer

- (id)takeContextSnapshot:(RenderContext *)context
{
  return [context snapshotScope];
}

- (void)renderNodeContent:(MarkdownASTNode *)node
                     into:(NSMutableAttributedString *)output
                  context:(RenderContext *)context
{
  if (output.length > 0 && ![output.string hasSuffix:@"\n"]) {
    [output appendAttributedString:kNewlineAttributedString];
  }

  NSInteger level = [node.attributes[@"level"] integerValue];
  if (level < 1 || level > 6)
    level = 1;

  HeadingStyle style = [self styleForLevel:level];
  [context setBlockStyle:BlockTypeHeading font:style.font color:style.color headingLevel:level];

  // Before the children: the links and images they register keep the positions they are rendered at.
  // After another block the top margin collapses into that block's bottom margin: only the part
  // above it is added.
  NSUInteger blockStart = output.length;
  NSUInteger start =
      blockStart + (blockStart == 0 ? applyBlockSpacingBefore(output, 0, style.marginTop)
                                    : applyParagraphSpacingBefore(output, NSMakeRange(blockStart, 0), style.marginTop));

  [_rendererFactory renderChildrenOfNode:node into:output context:context];

  NSRange range = NSMakeRange(start, output.length - start);
  if (range.length == 0) {
    if (blockStart > 0) {
      [output deleteCharactersInRange:NSMakeRange(blockStart, start - blockStart)];
    }
    return;
  }

  NSString *headingText = ENRMStringByExpandingLinkPills([output attributedSubstringFromRange:range]);

  // Metadata attribute used for post-processing (e.g., Export to Markdown/HTML)
  [output addAttribute:MarkdownTypeAttributeName value:kHeadingTypes[level] range:range];

  applyLineHeight(output, range, style.lineHeight);
  applyBaselineOffset(output, range);
  applyTextAlignment(output, range, style.textAlign);

  [context registerHeadingRange:range level:level text:headingText];
  applyParagraphSpacingAfter(output, start, style.marginBottom);
}

#pragma mark - Style Mapping

- (HeadingStyle)styleForLevel:(NSInteger)level
{
  StyleConfig *c = _config;
  switch (level) {
    case 1:
      return (HeadingStyle){c.h1Font, c.h1Color, c.h1MarginTop, c.h1MarginBottom, c.h1LineHeight, c.h1TextAlign};
    case 2:
      return (HeadingStyle){c.h2Font, c.h2Color, c.h2MarginTop, c.h2MarginBottom, c.h2LineHeight, c.h2TextAlign};
    case 3:
      return (HeadingStyle){c.h3Font, c.h3Color, c.h3MarginTop, c.h3MarginBottom, c.h3LineHeight, c.h3TextAlign};
    case 4:
      return (HeadingStyle){c.h4Font, c.h4Color, c.h4MarginTop, c.h4MarginBottom, c.h4LineHeight, c.h4TextAlign};
    case 5:
      return (HeadingStyle){c.h5Font, c.h5Color, c.h5MarginTop, c.h5MarginBottom, c.h5LineHeight, c.h5TextAlign};
    case 6:
      return (HeadingStyle){c.h6Font, c.h6Color, c.h6MarginTop, c.h6MarginBottom, c.h6LineHeight, c.h6TextAlign};
    default:
      return [self styleForLevel:1];
  }
}

@end