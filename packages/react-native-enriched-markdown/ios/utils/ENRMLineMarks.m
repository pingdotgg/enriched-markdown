#import "ENRMLineMarks.h"
#import "MarkdownASTNode.h"

static NSString *const kLeftToRightLine = @"\u200E\u200F\u200E";
static NSString *const kRightToLeftLine = @"\u200F\u200E\u200F";

BOOL ENRMOpensWithLineMark(MarkdownASTNode *node)
{
  while (node && node.type != MarkdownNodeTypeText) {
    node = node.children.firstObject;
  }
  return [node.content hasPrefix:kLeftToRightLine] || [node.content hasPrefix:kRightToLeftLine];
}

static NSRange ENRMNextLineMark(NSString *string, NSUInteger from)
{
  NSRange rest = NSMakeRange(from, string.length - from);
  NSRange ltr = [string rangeOfString:kLeftToRightLine options:NSLiteralSearch range:rest];
  NSRange rtl = [string rangeOfString:kRightToLeftLine options:NSLiteralSearch range:rest];
  return ltr.location < rtl.location ? ltr : rtl;
}

NSAttributedString *ENRMSelectionWithoutLineMarks(NSAttributedString *text, NSRange range)
{
  NSMutableAttributedString *result = [[text attributedSubstringFromRange:range] mutableCopy];
  NSUInteger removed = 0;
  // A selection can start or end between the marks, so they are looked up in the whole text.
  for (NSRange mark = ENRMNextLineMark(text.string, 0); mark.location != NSNotFound;
       mark = ENRMNextLineMark(text.string, NSMaxRange(mark))) {
    if (mark.location > 0 && NSLocationInRange(mark.location - 1, range) &&
        [text.string characterAtIndex:mark.location - 1] == 0x2029) {
      [result replaceCharactersInRange:NSMakeRange(mark.location - 1 - range.location - removed, 1)
                            withString:@"\u2028"];
    }
    NSRange selected = NSIntersectionRange(mark, range);
    if (selected.length > 0) {
      [result deleteCharactersInRange:NSMakeRange(selected.location - range.location - removed, selected.length)];
      removed += selected.length;
    }
  }
  return result;
}

NSString *ENRMStringWithoutLineMarks(NSString *text)
{
  return [[text stringByReplacingOccurrencesOfString:kLeftToRightLine
                                          withString:@""] stringByReplacingOccurrencesOfString:kRightToLeftLine
                                                                                    withString:@""];
}
