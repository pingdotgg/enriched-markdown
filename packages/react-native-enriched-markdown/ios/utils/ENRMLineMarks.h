#pragma once
#import <Foundation/Foundation.h>

@class MarkdownASTNode;

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// The host gives a line its own direction by opening it with LRM RLM LRM or RLM LRM RLM. Nobody types that,
/// so a copy can leave these marks out and keep the ones an author wrote.
BOOL ENRMOpensWithLineMark(MarkdownASTNode *_Nullable node);

/// `text` in `range` as it was before the host marked its lines, for copying.
NSAttributedString *ENRMSelectionWithoutLineMarks(NSAttributedString *text, NSRange range);

NSString *ENRMStringWithoutLineMarks(NSString *text);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
