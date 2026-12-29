#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/renderer/AttributedRenderer.h"
#import "../../ios/renderer/RenderContext.h"
#import "../../ios/styles/StyleConfig.h"
#import <XCTest/XCTest.h>

@interface ENRMHeadingSpacingTests : XCTestCase
@end

@implementation ENRMHeadingSpacingTests

- (NSAttributedString *)renderMarkdown:(NSString *)markdown
                                config:(StyleConfig *)config
                               context:(RenderContext *)context
{
  MarkdownASTNode *root = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown];
  AttributedRenderer *renderer = [[AttributedRenderer alloc] initWithConfig:config];
  return [renderer renderNodes:root.children context:context block:nil];
}

- (void)testRegisteredHeadingRangeCoversTheHeadingTextNotTheSpacer
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setH2MarginTop:16];
  RenderContext *context = [[RenderContext alloc] init];

  NSAttributedString *text = [self renderMarkdown:@"intro\n\n## Heading\n\nafter" config:config context:context];

  XCTAssertEqual(context.headingRanges.count, 1u);
  NSRange range = context.headingRanges.firstObject.rangeValue;
  XCTAssertEqualObjects([text.string substringWithRange:range], @"Heading");
}

- (void)testRegisteredLinkRangeCoversTheLinkInAHeadingNotTheSpacer
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setH2MarginTop:16];
  RenderContext *context = [[RenderContext alloc] init];

  NSAttributedString *text = [self renderMarkdown:@"intro\n\n## [Link](https://example.com)"
                                           config:config
                                          context:context];

  XCTAssertEqual(context.linkRanges.count, 1u);
  XCTAssertEqualObjects([text.string substringWithRange:context.linkRanges.firstObject.rangeValue], @"Link");
}

- (void)testHeadingMarginTopCollapsesIntoThePreviousBlocksMarginBottom
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setParagraphMarginBottom:16];
  [config setH2MarginTop:16];
  RenderContext *context = [[RenderContext alloc] init];

  NSAttributedString *text = [self renderMarkdown:@"intro\n\n## Heading" config:config context:context];

  // No spacer: the paragraph's bottom margin already covers the heading's top margin.
  NSRange heading = context.headingRanges.firstObject.rangeValue;
  XCTAssertEqualObjects([text.string substringToIndex:heading.location], @"intro\n");
}

@end
