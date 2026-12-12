#import "../../ios/attachments/ENRMLinkIconAttachment.h"
#import "../../ios/attachments/ENRMLinkPillAttachment.h"
#import "../../ios/attachments/ENRMLinkPillText.h"
#include "../../ios/internals/MeasurementCache.h"
#import "../../ios/segments/ENRMBlockquoteContainerView.h"
#import "../../ios/styles/StyleConfig.h"
#import "../../ios/utils/ENRMHighlightCoordinator.h"
#import "../../ios/utils/ENRMTextViewSetup.h"
#import "../../ios/utils/HTMLGenerator.h"
#import "../../ios/utils/LinkTapUtils.h"
#import <XCTest/XCTest.h>
#include <react/renderer/components/EnrichedMarkdownTextSpec/Props.h>

// Where a failed load lands: the attachment gives up its slot.
@interface ENRMLinkIconAttachment (ENRMLinkInlineIconTesting)
- (void)iconDidSettle:(nullable UIImage *)icon;
@end

@interface ENRMBlockquoteContainerView (ENRMLinkInlineIconTesting)
- (void)handleTextTap:(UITapGestureRecognizer *)recognizer;
@end

// A tap at a fixed point in a text view, without a touch.
@interface ENRMLinkIconTestTap : UITapGestureRecognizer
@property (nonatomic, strong) UIView *tappedView;
@property (nonatomic, assign) CGPoint point;
@end

@implementation ENRMLinkIconTestTap

- (UIView *)view
{
  return self.tappedView;
}

- (CGPoint)locationInView:(UIView *)view
{
  return self.point;
}

@end

@interface ENRMLinkInlineIconTests : XCTestCase
@end

@implementation ENRMLinkInlineIconTests {
  StyleConfig *_config;
  NSAttributedString *_text;
}

// "See [title](app://t/1) and [pill](app://p/1)." as rendered: an inline icon (placeholder and word joiner)
// before "title", and a pill placeholder for "pill". Built here rather than rendered: the test bundle
// links its own copy of the library, and NSClassFromString gives the classes the library code checks.
- (void)setUp
{
  NSString *iconPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"enrm-inline-icon.png"];
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4)]
      imageWithActions:^(UIGraphicsImageRendererContext *context) { [context fillRect:CGRectMake(0, 0, 4, 4)]; }];
  [UIImagePNGRepresentation(image) writeToFile:iconPath atomically:YES];
  UIFont *font = [UIFont systemFontOfSize:16];
  NSDictionary *attributes = @{NSFontAttributeName : font};

  ENRMLinkIconAttachment *icon = [[NSClassFromString(@"ENRMLinkIconAttachment") alloc] initWithIconUri:iconPath
                                                                                         iconTintColor:nil
                                                                                                  font:font
                                                                                        requestHeaders:nil];
  LinkVariantConfig *pillVariant = [NSClassFromString(@"LinkVariantConfig") new];
  pillVariant.pill = [NSClassFromString(@"LinkPillConfig") new];
  ENRMLinkPillAttachment *pill = [[NSClassFromString(@"ENRMLinkPillAttachment") alloc]
      initWithOriginalText:[[NSAttributedString alloc] initWithString:@"pill" attributes:attributes]
                   variant:pillVariant
                     label:nil
                   iconUri:nil
             iconTintColor:nil
                      font:font
            requestHeaders:nil];

  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:@"See " attributes:attributes];
  [text appendAttributedString:[NSAttributedString attributedStringWithAttachment:icon]];
  NSMutableDictionary *joiner = [attributes mutableCopy];
  joiner[ENRMLinkIconJoinerAttributeName] = @YES;
  [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"\u2060" attributes:joiner]];
  [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"title and " attributes:attributes]];
  [text appendAttributedString:[NSAttributedString attributedStringWithAttachment:pill]];
  [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"." attributes:attributes]];
  _text = text;
  _config = [[StyleConfig alloc] init];
}

- (NSRange)rangeOf:(NSString *)needle
{
  return [_text.string rangeOfString:needle];
}

// The icon is a placeholder and a word joiner in storage; neither leaves the view, and the pill is its text again.
- (void)testCopiedTextHasNoIconCharacters
{
  XCTAssertTrue([_text.string containsString:@"\uFFFC\u2060title"], @"%@", _text.string);
  XCTAssertEqualObjects(ENRMStringByExpandingLinkPills(_text), @"See title and pill.");
  NSString *html = generateHTML(_text, _config);
  XCTAssertFalse([html containsString:@"\uFFFC"], @"%@", html);
  XCTAssertFalse([html containsString:@"\u2060"], @"%@", html);
}

// A selection maps to the same text once the icon is gone and the pill is expanded.
- (void)testSelectionRangesMapAcrossTheIconAndAPill
{
  NSUInteger icon = [self rangeOf:@"\uFFFC\u2060"].location;
  NSUInteger pill = NSMaxRange([self rangeOf:@" and "]);
  NSString *expected[] = {@"title", @"title", @"title and pill"};
  NSRange selections[] = {
      NSMakeRange(icon, NSMaxRange([self rangeOf:@"title"]) - icon),         // starts at the icon
      NSMakeRange(icon + 1, NSMaxRange([self rangeOf:@"title"]) - icon - 1), // starts between icon and joiner
      NSMakeRange(icon, pill + 1 - icon),                                    // spans the icon and the pill
  };
  for (int i = 0; i < 3; i++) {
    NSRange range = selections[i];
    NSAttributedString *expanded = ENRMAttributedStringByExpandingLinkPills(_text, &range);
    XCTAssertEqualObjects([expanded.string substringWithRange:range], expected[i], @"selection %d", i);
  }
}

// A wrapping label restores the original reference even when selection starts on a continuation line.
- (void)testReplacementLabelsPreserveSourceAndLinkMenuTitles
{
  NSMutableAttributedString *text = [_text mutableCopy];
  NSRange old = [text.string rangeOfString:@"title"];
  NSString *label = @"InternationalizationConfigurationWithoutWordBreaks.generated.ts";
  [text replaceCharactersInRange:old withString:label];
  NSRange shown = NSMakeRange(old.location - 2, label.length + 2);
  NSDictionary *controls = @{NSFontAttributeName : [UIFont systemFontOfSize:16]};
  [text insertAttributedString:[[NSAttributedString alloc] initWithString:@"\u2069" attributes:controls]
                       atIndex:NSMaxRange(shown)];
  [text insertAttributedString:[[NSAttributedString alloc] initWithString:@"\u2068\u2060" attributes:controls]
                       atIndex:shown.location];
  shown.length += 3;
  ENRMLinkLabel *replacement = [NSClassFromString(@"ENRMLinkLabel") new];
  replacement.label = label;
  replacement.originalText = [[NSAttributedString alloc]
      initWithString:@"authored/path.ts"
          attributes:@{NSLinkAttributeName : @"app://t/1", NSFontAttributeName : [UIFont systemFontOfSize:16]}];
  [text addAttribute:ENRMLinkLabelAttributeName value:replacement range:shown];
  [text addAttribute:@"linkURL" value:@"app://t/1" range:shown];
  [text addAttribute:NSLinkAttributeName value:@"app://t/1" range:shown];
  XCTAssertEqualObjects(linkTitleAtIndex(text, shown.location), label);
  XCTAssertEqualObjects(linkTitleAtIndex(text, shown.location + 30), label);
  XCTAssertEqualObjects(ENRMStringByExpandingLinkPills(text), @"See authored/path.ts and pill.");
  NSRange selection = NSMakeRange(shown.location + 20, 8);
  NSAttributedString *expanded = ENRMAttributedStringByExpandingLinkPills(text, &selection);
  XCTAssertEqualObjects([expanded.string substringWithRange:selection], @"authored/path.ts");
  NSString *html = generateHTML(text, _config);
  XCTAssertTrue([html containsString:@"authored/path.ts"]);
  XCTAssertFalse([html containsString:@"\uFFFC"]);
  XCTAssertFalse([html containsString:@"\u2060"]);
  XCTAssertFalse([html containsString:@"\u2068"]);
  XCTAssertFalse([html containsString:@"\u2069"]);

  for (NSNumber *size in @[ @16, @24, @32 ]) {
    [text addAttribute:NSFontAttributeName
                 value:[UIFont systemFontOfSize:size.doubleValue]
                 range:NSMakeRange(0, text.length)];
    UITextView *view = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, 200, 600)];
    view.textContainerInset = UIEdgeInsetsZero;
    view.textContainer.lineFragmentPadding = 0;
    view.attributedText = text;
    [view.layoutManager ensureLayoutForTextContainer:view.textContainer];
    NSRange glyphs = [view.layoutManager glyphRangeForCharacterRange:shown actualCharacterRange:NULL];
    __block NSUInteger lines = 0;
    [view.layoutManager enumerateLineFragmentsForGlyphRange:glyphs
                                                 usingBlock:^(CGRect rect, CGRect used, NSTextContainer *container,
                                                              NSRange range, BOOL *stop) {
                                                   XCTAssertLessThanOrEqual(CGRectGetMaxX(used), 200.5);
                                                   lines++;
                                                 }];
    XCTAssertGreaterThan(lines, 1u);
  }
}

// Selection reads only the selected slice, which can start between the icon and its joiner.
- (void)testASliceStartingAtTheWordJoinerDropsIt
{
  NSUInteger joiner = [self rangeOf:@"\u2060"].location;
  NSRange title = [self rangeOf:@"title"];
  NSAttributedString *slice = [_text attributedSubstringFromRange:NSMakeRange(joiner, NSMaxRange(title) - joiner)];
  XCTAssertEqualObjects(ENRMStringByExpandingLinkPills(slice), @"title");
}

// An index into the rendered text maps to the same character in the text with icons removed and pills expanded.
- (void)testAnIndexMapsIntoTheExpandedText
{
  NSUInteger index = [self rangeOf:@"."].location;
  NSString *text = ENRMStringByExpandingLinkPillsAtIndex(_text, &index);
  XCTAssertEqualObjects(text, @"See title and pill.");
  XCTAssertEqual([text characterAtIndex:index], '.');

  // A press on the icon reports the link's first character.
  index = [self rangeOf:@"\u2060"].location;
  ENRMStringByExpandingLinkPillsAtIndex(_text, &index);
  XCTAssertEqual([text characterAtIndex:index], 't');
}

// onTextPress reports the tapped block as onRenderedTextChange does, icon and pill placeholders included,
// so its index points into the rendered text.
- (void)testATextPressReportsTheRenderedText
{
  UITextView *textView = [[UITextView alloc] initWithFrame:CGRectMake(0, 0, 320, 80)];
  textView.textContainerInset = UIEdgeInsetsZero;
  textView.textContainer.lineFragmentPadding = 0;
  ENRMAttachLayoutManager(textView, nil);
  textView.attributedText = _text;
  [textView.layoutManager ensureLayoutForTextContainer:textView.textContainer];
  NSRange glyphs = [textView.layoutManager glyphRangeForCharacterRange:[self rangeOf:@"."] actualCharacterRange:NULL];
  CGRect rect = [textView.layoutManager boundingRectForGlyphRange:glyphs inTextContainer:textView.textContainer];
  ENRMLinkIconTestTap *tap = [[ENRMLinkIconTestTap alloc] initWithTarget:nil action:nil];
  tap.tappedView = textView;
  tap.point = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));

  ENRMBlockquoteContainerView *quote = [[ENRMBlockquoteContainerView alloc] initWithConfig:_config];
  __block NSString *pressedText = nil;
  __block NSInteger pressedIndex = -1;
  quote.onTextPress = ^(NSInteger index, NSString *text) {
    pressedIndex = index;
    pressedText = text;
  };
  [quote handleTextTap:tap];

  ENRMHighlightCoordinator *coordinator = [[ENRMHighlightCoordinator alloc] initWithHost:quote];
  [coordinator setBlockViews:@[ textView ]];
  XCTAssertEqualObjects(pressedText, coordinator.renderedText);
  XCTAssertEqual([coordinator.renderedText characterAtIndex:(NSUInteger)pressedIndex], '.');
}

// A new icon changes the measured width, so it must change the cached-measurement key.
- (void)testTheStyleFingerprintFollowsTheInlineIcon
{
  facebook::react::EnrichedMarkdownTextMarkdownStyleStruct style{};
  style.linkVariants.push_back({});
  style.linkVariants[0].inlineIcon.iconUri = "a.png";
  size_t first = facebook::react::computeStyleFingerprint(style);
  style.linkVariants[0].inlineIcon.iconUri = "b.png";
  XCTAssertNotEqual(first, facebook::react::computeStyleFingerprint(style));
}

// The table grid measures and draws its cells as strings, not in a text view. There an icon that failed to
// load must take no room, as in a text view: no gap before the link text, and no taller line.
- (void)testAFailedIconTakesNoRoomInStringDrawing
{
  UIFont *font = [UIFont systemFontOfSize:16];
  NSDictionary *attributes = @{NSFontAttributeName : font};
  ENRMLinkIconAttachment *icon =
      [[NSClassFromString(@"ENRMLinkIconAttachment") alloc] initWithIconUri:@"enrm-missing-inline-icon"
                                                              iconTintColor:nil
                                                                       font:font
                                                             requestHeaders:nil];
  [icon iconDidSettle:nil];

  NSMutableAttributedString *withIcon = [[NSMutableAttributedString alloc] init];
  [withIcon appendAttributedString:[NSAttributedString attributedStringWithAttachment:icon]];
  [withIcon appendAttributedString:[[NSAttributedString alloc] initWithString:@"\u2060Docs" attributes:attributes]];
  NSAttributedString *plain = [[NSAttributedString alloc] initWithString:@"Docs" attributes:attributes];

  CGSize limit = CGSizeMake(300, CGFLOAT_MAX);
  CGRect measured = [withIcon boundingRectWithSize:limit options:NSStringDrawingUsesLineFragmentOrigin context:nil];
  CGRect expected = [plain boundingRectWithSize:limit options:NSStringDrawingUsesLineFragmentOrigin context:nil];
  XCTAssertEqualWithAccuracy(measured.size.width, expected.size.width, 0.5);
  XCTAssertEqualWithAccuracy(measured.size.height, expected.size.height, 0.5);
}

@end
