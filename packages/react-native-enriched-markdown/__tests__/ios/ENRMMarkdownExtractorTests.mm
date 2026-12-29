#import "../../ios/parser/ENRMMarkdownParser.h"
#import "../../ios/parser/MarkdownASTNode.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMTextRenderer.h"
#import "ListItemRenderer.h"
#import "MarkdownExtractor.h"
#import <XCTest/XCTest.h>

@interface ENRMMarkdownExtractorTests : XCTestCase
@end

@implementation ENRMMarkdownExtractorTests

- (UIFont *)enrmExtractorBoldFont
{
  return [UIFont boldSystemFontOfSize:16];
}

- (void)testBoldSplitAcrossAttributeRunsCopiesAsOneSpan
{
  NSMutableAttributedString *text =
      [[NSMutableAttributedString alloc] initWithString:@"What"
                                             attributes:@{NSFontAttributeName : [self enrmExtractorBoldFont]}];
  // Any attribute without inline meaning splits the run after the first character.
  [text addAttribute:@"ENRMTestUnrelatedAttribute" value:@YES range:NSMakeRange(0, 1)];

  XCTAssertEqualObjects(extractMarkdownFromAttributedString(text, NSMakeRange(0, text.length)), @"**What**");
}

- (void)testBoldAtListItemStartCopiesAsOneSpan
{
  NSDictionary *listAttrs = @{
    ListDepthAttribute : @0,
    ListTypeAttribute : @0,
    ListItemNumberAttribute : @1,
  };
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:@"What: next"
                                                                           attributes:listAttrs];
  [text addAttribute:NSFontAttributeName value:[self enrmExtractorBoldFont] range:NSMakeRange(0, 4)];
  [text addAttribute:NSFontAttributeName value:[UIFont systemFontOfSize:16] range:NSMakeRange(4, 6)];
  // ListItemRenderer anchors the bullet marker on the item's first grapheme.
  [text addAttribute:ListItemMarkerStartAttribute value:@[] range:NSMakeRange(0, 1)];

  XCTAssertEqualObjects(extractMarkdownFromAttributedString(text, NSMakeRange(0, text.length)), @"- **What**: next");
}

- (void)testAdjacentRunsWithDifferentFormattingStayWrappedSeparately
{
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:@"ab"];
  [text addAttribute:NSFontAttributeName value:[self enrmExtractorBoldFont] range:NSMakeRange(0, 1)];
  [text addAttribute:NSFontAttributeName value:[UIFont italicSystemFontOfSize:16] range:NSMakeRange(1, 1)];

  XCTAssertEqualObjects(extractMarkdownFromAttributedString(text, NSMakeRange(0, text.length)), @"**a***b*");
}

- (void)testBlocksInAQuoteStaySeparateAndQuoted
{
  StyleConfig *config = [[StyleConfig alloc] init];
  [config setBlockquoteMarginBottom:20];
  [config setH2MarginTop:8];
  for (NSString *quote in @[
         @"> one\n>\n> two", @"> one\n>\n> > nested\n>\n> two", @"> > one\n> >\n> > two",
         @"> one\n>\n> - a\n> - b\n>\n> two", @"> one\n\n> two", @"> ## title", @"> ## title\n>\n> one",
         @"> one\n>\n> ## title", @"> > ## title\n> >\n> > one", @"> one\n>\n> ---\n>\n> two",
         @"> one\n>\n> ![image](https://example.com/a.png)\n>\n> two"
       ]) {
    NSString *markdown = [NSString stringWithFormat:@"before\n\n%@\n\nafter", quote];
    MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:markdown
                                                                      flags:[ENRMMd4cFlags defaultFlags]
                                                                      isGFM:YES];
    NSAttributedString *text =
        ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0).attributedText;
    XCTAssertEqualObjects(extractMarkdownFromAttributedString(text, NSMakeRange(0, text.length)), markdown);
  }

  // A selection that is only the heading, which nothing after it flushes.
  MarkdownASTNode *ast = [[[ENRMMarkdownParser alloc] init] parseMarkdown:@"> ## Warning"
                                                                    flags:[ENRMMd4cFlags defaultFlags]
                                                                    isGFM:YES];
  NSAttributedString *text =
      ENRMRenderASTNodes(ast.children, config, NO, YES, 0, NSLineBreakStrategyStandard, 0).attributedText;
  NSString *copied = extractMarkdownFromAttributedString(text, NSMakeRange(0, text.length));
  XCTAssertEqualObjects([copied stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet], @"> ## Warning");
}

@end
