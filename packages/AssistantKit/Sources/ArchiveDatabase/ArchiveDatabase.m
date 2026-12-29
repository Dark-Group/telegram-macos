#import "ArchiveDatabase.h"
#import <sqlcipher/sqlite3.h>

@implementation ArchiveDatabase {
    sqlite3 *_handle;
}

- (nullable instancetype)initWithPath:(NSString *)path key:(NSData *)key error:(NSError **)error {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    if (key.length != 32) {
        [self fail:SQLITE_MISUSE error:error];
        return nil;
    }
    int status = sqlite3_open_v2(path.fileSystemRepresentation, &_handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, NULL);
    if (status == SQLITE_OK) {
        NSMutableString *raw = [NSMutableString stringWithString:@"x'"];
        const uint8_t *bytes = key.bytes;
        for (NSUInteger i = 0; i < key.length; i++) {
            [raw appendFormat:@"%02x", bytes[i]];
        }
        [raw appendString:@"'"];
        status = sqlite3_key(_handle, raw.UTF8String, (int)raw.length);
    }
    if (status != SQLITE_OK) {
        [self fail:status error:error];
        [self close];
        return nil;
    }
    sqlite3_busy_timeout(_handle, 5000);
    NSArray<NSArray *> *cipher = [self run:@"PRAGMA cipher_version" with:@[] error:NULL];
    if ([self run:@"PRAGMA cipher_plaintext_header_size = 0" with:@[] error:NULL] == nil || ![cipher.firstObject.firstObject isKindOfClass:NSString.class] || [cipher.firstObject.firstObject length] == 0) {
        [self fail:SQLITE_MISUSE error:error];
        [self close];
        return nil;
    }
    return self;
}

- (nullable NSArray<NSArray *> *)run:(NSString *)sql with:(NSArray *)values error:(NSError **)error {
    if (_handle == NULL) {
        [self fail:SQLITE_MISUSE error:error];
        return nil;
    }
    sqlite3_stmt *statement = NULL;
    int status = sqlite3_prepare_v2(_handle, sql.UTF8String, -1, &statement, NULL);
    if (status == SQLITE_OK && sqlite3_bind_parameter_count(statement) != (int)values.count) {
        status = SQLITE_RANGE;
    }
    for (int i = 0; status == SQLITE_OK && i < (int)values.count; i++) {
        id value = values[i];
        if ([value isKindOfClass:NSString.class]) {
            NSData *text = [value dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
            status = sqlite3_bind_text64(statement, i + 1, text.length > 0 ? text.bytes : "", text.length, SQLITE_TRANSIENT, SQLITE_UTF8);
        } else if ([value isKindOfClass:NSNumber.class]) {
            status = sqlite3_bind_int64(statement, i + 1, [value longLongValue]);
        } else if (value == NSNull.null) {
            status = sqlite3_bind_null(statement, i + 1);
        } else {
            status = SQLITE_MISMATCH;
        }
    }
    NSMutableArray<NSArray *> *rows = [NSMutableArray array];
    while (status == SQLITE_OK || status == SQLITE_ROW) {
        status = sqlite3_step(statement);
        if (status != SQLITE_ROW) {
            break;
        }
        int count = sqlite3_column_count(statement);
        NSMutableArray *row = [NSMutableArray arrayWithCapacity:count];
        for (int i = 0; i < count; i++) {
            switch (sqlite3_column_type(statement, i)) {
                case SQLITE_INTEGER:
                    [row addObject:@(sqlite3_column_int64(statement, i))];
                    break;
                case SQLITE_TEXT: {
                    const unsigned char *text = sqlite3_column_text(statement, i);
                    NSString *string = [[NSString alloc] initWithBytes:text length:sqlite3_column_bytes(statement, i) encoding:NSUTF8StringEncoding];
                    [row addObject:string ?: @""];
                    break;
                }
                default:
                    [row addObject:NSNull.null];
            }
        }
        [rows addObject:row];
    }
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE) {
        [self fail:status error:error];
        return nil;
    }
    return rows;
}

- (void)close {
    sqlite3_close_v2(_handle);
    _handle = NULL;
}

- (void)dealloc {
    [self close];
}

- (void)fail:(int)status error:(NSError **)error {
    if (error != NULL) {
        *error = [NSError errorWithDomain:@"ArchiveDatabase" code:status userInfo:nil];
    }
}

@end
