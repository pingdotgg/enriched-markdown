#import "ENRMImageDownloader.h"
#import "ENRMImageAttachment.h"
#import "ENRMLocalImageLoader.h"
#import <CommonCrypto/CommonDigest.h>
#import <SDWebImageSVGCoder/SDImageSVGCoder.h>
#include <TargetConditionals.h>
#import <objc/runtime.h>

static const void *kSvgImageKey = &kSvgImageKey;

static const NSUInteger kDiskCacheMemoryCapacity = 10 * 1024 * 1024;
static const NSUInteger kDiskCacheDiskCapacity = 100 * 1024 * 1024;

NSUInteger ENRMImageByteCost(RCTUIImage *image)
{
  CGImageRef cgImage = image.CGImage;
  if (!cgImage)
    return 0;
  return CGImageGetBytesPerRow(cgImage) * CGImageGetHeight(cgImage);
}

// CoreSVG ignores ":hover" and applies the rule at rest, which recolours the count of a Shields
// social badge. Nothing hovers a decoded image, so drop those selectors, and rules left with none.
static NSString *ENRMCssWithoutHover(NSString *css)
{
  NSCharacterSet *braces = [NSCharacterSet characterSetWithCharactersInString:@"{}"];
  NSMutableString *kept = [NSMutableString stringWithCapacity:css.length];
  NSUInteger position = 0;
  while (position < css.length) {
    NSRange brace = [css rangeOfCharacterFromSet:braces options:0 range:NSMakeRange(position, css.length - position)];
    if (brace.location == NSNotFound)
      break;
    NSString *selectors = [css substringWithRange:NSMakeRange(position, brace.location - position)];
    position = NSMaxRange(brace);
    if ([css characterAtIndex:brace.location] == '{' && [selectors containsString:@":hover"]) {
      NSRange cdata = [selectors rangeOfString:@"<![CDATA["];
      if (cdata.location != NSNotFound) {
        [kept appendString:[selectors substringToIndex:NSMaxRange(cdata)]];
        selectors = [selectors substringFromIndex:NSMaxRange(cdata)];
      }
      NSPredicate *atRest = [NSPredicate predicateWithFormat:@"NOT SELF CONTAINS ':hover'"];
      NSArray<NSString *> *remaining =
          [[selectors componentsSeparatedByString:@","] filteredArrayUsingPredicate:atRest];
      if (remaining.count == 0) {
        NSRange end = [css rangeOfString:@"}" options:0 range:NSMakeRange(position, css.length - position)];
        position = end.location == NSNotFound ? css.length : NSMaxRange(end);
        continue;
      }
      selectors = [remaining componentsJoinedByString:@","];
    }
    [kept appendString:selectors];
    [kept appendString:[css substringWithRange:brace]];
  }
  [kept appendString:[css substringFromIndex:position]];
  return kept;
}

static NSString *ENRMSvgWithoutHover(NSString *svg)
{
  if (![svg containsString:@":hover"])
    return svg;
  NSMutableString *result = [NSMutableString stringWithCapacity:svg.length];
  NSUInteger position = 0;
  while (position < svg.length) {
    NSRange rest = NSMakeRange(position, svg.length - position);
    NSRange open = [svg rangeOfString:@"<style" options:0 range:rest];
    NSRange close = open.location == NSNotFound
                        ? open
                        : [svg rangeOfString:@"</style"
                                     options:0
                                       range:NSMakeRange(open.location, svg.length - open.location)];
    NSRange tagEnd = close.location == NSNotFound
                         ? close
                         : [svg rangeOfString:@">"
                                      options:0
                                        range:NSMakeRange(open.location, close.location - open.location)];
    if (tagEnd.location == NSNotFound) {
      if (close.location == NSNotFound)
        break;
      [result appendString:[svg substringWithRange:NSMakeRange(position, NSMaxRange(close) - position)]];
    } else {
      NSUInteger cssStart = NSMaxRange(tagEnd);
      [result appendString:[svg substringWithRange:NSMakeRange(position, cssStart - position)]];
      [result
          appendString:ENRMCssWithoutHover([svg substringWithRange:NSMakeRange(cssStart, close.location - cssStart)])];
      [result appendString:[svg substringWithRange:close]];
    }
    position = NSMaxRange(close);
  }
  [result appendString:[svg substringFromIndex:position]];
  return result;
}

// CoreSVG skips everything inside an <a>, and Shields badges put their labels there. A link
// does nothing in a decoded image, so draw it as the group it otherwise is.
static NSData *ENRMSvgDataForCoreSVG(NSData *data)
{
  NSString *svg = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
  if (!svg)
    return data;
  svg = ENRMSvgWithoutHover(svg);
  static NSRegularExpression *linkTag;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    linkTag = [NSRegularExpression regularExpressionWithPattern:@"<(/?)((?:[A-Za-z_][\\w.-]*:)?)a(?=[\\s/>])"
                                                        options:0
                                                          error:nil];
  });
  return [[linkTag stringByReplacingMatchesInString:svg
                                            options:0
                                              range:NSMakeRange(0, svg.length)
                                       withTemplate:@"<$1$2g"] dataUsingEncoding:NSUTF8StringEncoding];
}

RCTUIImage *ENRMDecodeImageData(NSData *data)
{
  if (data.length == 0)
    return nil;
#if !TARGET_OS_OSX
  RCTUIImage *image = [RCTUIImage imageWithData:data];
#else
  RCTUIImage *image = [[RCTUIImage alloc] initWithData:data];
#endif
  if (image)
    return image;
  SDImageSVGCoder *svg = SDImageSVGCoder.sharedCoder;
  // A vector image: it draws sharp at whatever size the attachment scales it to.
  image = [svg canDecodeFromData:data] ? [svg decodedImageWithData:ENRMSvgDataForCoreSVG(data) options:nil] : nil;
  if (image)
    objc_setAssociatedObject(image, kSvgImageKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return image;
}

BOOL ENRMImageIsSvg(RCTUIImage *image)
{
  return objc_getAssociatedObject(image, kSvgImageKey) != nil;
}

NSUInteger ENRMDecodedImageCost(RCTUIImage *image, NSData *data)
{
  NSUInteger cost = ENRMImageByteCost(image);
  return cost > 0 ? cost : data.length;
}

static NSDictionary<NSString *, NSString *> *ENRMNormalizedImageHeaders(NSDictionary<NSString *, NSString *> *headers)
{
  NSMutableDictionary<NSString *, NSString *> *normalized = [NSMutableDictionary dictionary];
  for (NSString *name in [headers.allKeys sortedArrayUsingSelector:@selector(compare:)])
    normalized[name.lowercaseString] = headers[name];
  return normalized;
}

NSDictionary<NSString *, NSString *> *
ENRMMergeImageRequestHeaders(NSDictionary<NSString *, NSString *> *documentHeaders,
                             NSDictionary<NSString *, NSString *> *sourceHeaders)
{
  NSMutableDictionary<NSString *, NSString *> *merged = [NSMutableDictionary dictionary];
  for (NSString *name in documentHeaders) {
    merged[name.lowercaseString] = documentHeaders[name];
  }
  for (NSString *name in sourceHeaders) {
    merged[name.lowercaseString] = sourceHeaders[name];
  }
  return merged;
}

NSString *ENRMImageCacheKey(NSString *url, NSDictionary<NSString *, NSString *> *headers)
{
  if (headers.count == 0) {
    return url;
  }
  NSDictionary<NSString *, NSString *> *normalized = ENRMNormalizedImageHeaders(headers);
  NSArray<NSString *> *names = [normalized.allKeys sortedArrayUsingSelector:@selector(compare:)];
  NSMutableArray<NSString *> *pairs = [NSMutableArray arrayWithCapacity:names.count];
  for (NSString *name in names) {
    [pairs addObject:[NSString stringWithFormat:@"%@:%@", name, normalized[name]]];
  }
  NSString *joined = [pairs componentsJoinedByString:@"\n"];
  NSData *data = [joined dataUsingEncoding:NSUTF8StringEncoding];
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
  NSMutableString *hash = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
  for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
    [hash appendFormat:@"%02x", digest[i]];
  }
  return [NSString stringWithFormat:@"%@|%@", url, hash];
}

@implementation ENRMImageDownloader {
  NSURLSession *_session;
  NSURLSession *_headerSession;
  NSMutableDictionary<NSString *, NSMutableArray<ENRMImageDownloadCompletion> *> *_inFlightRequests;
}

+ (instancetype)shared
{
  static ENRMImageDownloader *instance;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{ instance = [[ENRMImageDownloader alloc] init]; });
  return instance;
}

- (instancetype)init
{
  self = [super init];
  if (self) {
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
    config.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:kDiskCacheMemoryCapacity
                                                    diskCapacity:kDiskCacheDiskCapacity
                                                    directoryURL:nil];
    config.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;
    config.timeoutIntervalForRequest = 15;
    config.timeoutIntervalForResource = 30;
    _session = [NSURLSession sessionWithConfiguration:config];
    // No URL cache: it keys by URL alone and would mix header sets.
    NSURLSessionConfiguration *headerConfig = [config copy];
    headerConfig.URLCache = nil;
    _headerSession = [NSURLSession sessionWithConfiguration:headerConfig];
    _inFlightRequests = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)downloadURL:(NSString *)url
            headers:(NSDictionary<NSString *, NSString *> *)headers
         completion:(ENRMImageDownloadCompletion)completion
{
  if (url.length == 0) {
    completion(nil);
    return;
  }

  headers = ENRMNormalizedImageHeaders(headers);
  BOOL isLocal = ENRMIsLocalImageURL(url);
  NSString *cacheKey = isLocal ? url : ENRMImageCacheKey(url, headers);

  RCTUIImage *cached = [[ENRMImageAttachment originalImageCache] objectForKey:cacheKey];
  if (cached) {
    completion(cached);
    return;
  }

  if (isLocal) {
    RCTUIImage *local = ENRMLoadLocalImage(url);
    if (local) {
      [[ENRMImageAttachment originalImageCache] setObject:local forKey:cacheKey cost:ENRMImageByteCost(local)];
    }
    completion(local);
    return;
  }

  @synchronized(_inFlightRequests) {
    NSMutableArray *existing = _inFlightRequests[cacheKey];
    if (existing) {
      [existing addObject:completion];
      return;
    }
    _inFlightRequests[cacheKey] = [NSMutableArray arrayWithObject:completion];
  }

  NSURL *nsURL = [NSURL URLWithString:url];
  if (!nsURL) {
    [self dispatchCallbacksForKey:cacheKey image:nil];
    return;
  }

  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:nsURL];
  [headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
    [request setValue:value forHTTPHeaderField:name];
  }];

  NSURLSession *session = headers.count > 0 ? _headerSession : _session;
  [[session dataTaskWithRequest:request
              completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                RCTUIImage *image = error ? nil : ENRMDecodeImageData(data);

                if (image) {
                  [[ENRMImageAttachment originalImageCache] setObject:image
                                                               forKey:cacheKey
                                                                 cost:ENRMDecodedImageCost(image, data)];
                }

                [self dispatchCallbacksForKey:cacheKey image:image];
              }] resume];
}

- (void)dispatchCallbacksForKey:(NSString *)cacheKey image:(RCTUIImage *_Nullable)image
{
  NSArray<ENRMImageDownloadCompletion> *callbacks;
  @synchronized(_inFlightRequests) {
    callbacks = [_inFlightRequests[cacheKey] copy];
    [_inFlightRequests removeObjectForKey:cacheKey];
  }

  if (!callbacks)
    return;

  dispatch_async(dispatch_get_main_queue(), ^{
    for (ENRMImageDownloadCompletion cb in callbacks) {
      cb(image);
    }
  });
}

@end
