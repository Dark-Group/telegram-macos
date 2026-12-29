#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ArchiveDatabase : NSObject

- (instancetype)init NS_UNAVAILABLE;
- (nullable instancetype)initWithPath:(NSString *)path key:(NSData *)key error:(NSError **)error;
- (nullable NSArray<NSArray *> *)run:(NSString *)sql with:(NSArray *)values error:(NSError **)error;
- (void)close;

@end

NS_ASSUME_NONNULL_END
