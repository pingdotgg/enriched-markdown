#import "ENRMImageRenderer.h"
#import "ENRMImageAttachment.h"
#import "MarkdownASTNode.h"
#import "RenderContext.h"
#import "RendererFactory.h"
#import "StyleConfig.h"

static const unichar kLineBreak = '\n';
static const unichar kZeroWidthSpace = 0x200B;

/// Two or more images, linked or not, with only breaks and spaces between: a badge row.
static BOOL ENRMIsImageRow(MarkdownASTNode *_Nullable paragraph)
{
  NSUInteger images = 0;
  for (MarkdownASTNode *child in paragraph.children) {
    if (child.type == MarkdownNodeTypeImage) {
      images++;
    } else if (child.type == MarkdownNodeTypeLink && child.children.count > 0) {
      for (MarkdownASTNode *linked in child.children) {
        if (linked.type != MarkdownNodeTypeImage)
          return NO;
      }
      images += child.children.count;
    } else if (child.type != MarkdownNodeTypeLineBreak && child.type != MarkdownNodeTypeSoftBreak &&
               !(child.type == MarkdownNodeTypeText &&
                 [child.content stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length == 0)) {
      return NO;
    }
  }
  return images >= 2;
}

@implementation ENRMImageRenderer

- (void)renderNodeContent:(MarkdownASTNode *)node
                     into:(NSMutableAttributedString *)output
                  context:(RenderContext *)context
{
  NSString *imageURL = node.attributes[@"url"];
  if (!imageURL || imageURL.length == 0) {
    return;
  }

  BOOL isInline = [self isInlineImageInOutput:output] || ENRMIsImageRow(context.currentParagraph);
  // Stamped by the parser only while image sources are overridden (BlockSlots.hpp).
  NSString *occurrenceId = node.attributes[@"imageOccurrenceId"];
  ENRMImageSourceOverride *source = occurrenceId ? _config.imageSourceOverrides[occurrenceId] : nil;
  // Extract alt text from children (![alt text](url) - "alt text" is in children)
  NSString *altText = [self extractTextFromNode:node];
  ENRMImageAttachment *attachment = [ENRMImageAttachment attachmentForURL:imageURL
                                                                   source:source
                                                                  altText:altText
                                                                   config:_config
                                                                 isInline:isInline];

  NSUInteger startIndex = output.length;

  if (isInline) {
    attachment.textFont = [context getTextAttributes][NSFontAttributeName];
  }

  NSAttributedString *imageString = [NSAttributedString attributedStringWithAttachment:attachment];
  [output appendAttributedString:imageString];

  NSRange imageRange = NSMakeRange(startIndex, output.length - startIndex);
  [context registerImageRange:imageRange altText:altText url:imageURL];
}

- (NSString *)extractTextFromNode:(MarkdownASTNode *)node
{
  if (!node)
    return @"";

  NSMutableString *buffer = [NSMutableString string];
  [self _appendChildTextFromNode:node toBuffer:buffer];
  return [buffer stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void)_appendChildTextFromNode:(MarkdownASTNode *)node toBuffer:(NSMutableString *)buffer
{
  if (node.content.length > 0) {
    [buffer appendString:node.content];
  } else if (node.type == MarkdownNodeTypeSoftBreak || node.type == MarkdownNodeTypeLineBreak) {
    [buffer appendString:@" "];
  }

  for (MarkdownASTNode *child in node.children) {
    [self _appendChildTextFromNode:child toBuffer:buffer];
  }
}

- (BOOL)isInlineImageInOutput:(NSAttributedString *)output
{
  if (output.length == 0) {
    return NO;
  }

  unichar lastChar = [output.string characterAtIndex:output.length - 1];
  return (lastChar != kLineBreak && lastChar != kZeroWidthSpace);
}

@end