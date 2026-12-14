#import <objc/runtime.h>
#import "UYTRangeDownload.h"
#import "UYTFileSize.h"
#import "UYTLog.h"

// Open-ended media GETs can transfer at barely playback speed.
// Keep one real background task per leg and feed uYou whole-file progress.
static const int64_t UYTPartSize = 8 * 1024 * 1024;
static char UYTPartialPathKey;

// uYou archives the item and its URL, but no live tasks or associated objects.
// The same partial must be discoverable after a relaunch, even on deletion.
static NSString *UYTPartialPath(DownloadItem *item, NSURL *url, int64_t *total) {
    if (!item.filePath.length || ![url.host.lowercaseString hasSuffix:@".googlevideo.com"]) return nil;
    int64_t length = 0;
    NSInteger itag = 0;
    for (NSURLQueryItem *q in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems) {
        if ([q.name isEqualToString:@"range"]) return nil;
        if ([q.name isEqualToString:@"clen"]) length = q.value.longLongValue;
        if ([q.name isEqualToString:@"itag"]) itag = q.value.integerValue;
    }
    if (length <= 0 || itag <= 0) return nil;
    if (total) *total = length;
    return [item.filePath stringByAppendingFormat:@".%ld.%lld.part", (long)itag, length];
}

@interface UYTRangeDownload ()
@property (nonatomic, weak) DownloadItem *item;
@property (nonatomic, strong) AFURLSessionManager *manager;
@property (nonatomic, copy) NSURLRequest *request;
@property (nonatomic, copy) UYTDownloadProgress progress;
@property (nonatomic, copy) UYTDownloadDestination destination;
@property (nonatomic, copy) UYTDownloadCompletion completion;
@property (nonatomic, copy) NSString *partialPath;
@property (nonatomic) int64_t length;
@end

@implementation UYTRangeDownload

+ (NSURLSessionDownloadTask *)taskForItem:(DownloadItem *)item
                                  manager:(AFURLSessionManager *)manager
                                  request:(NSURLRequest *)request
                                 progress:(UYTDownloadProgress)progress
                              destination:(UYTDownloadDestination)destination
                               completion:(UYTDownloadCompletion)completion {
    if (!destination || !completion || ![request.HTTPMethod isEqualToString:@"GET"] ||
        [request valueForHTTPHeaderField:@"Range"] || UYTSizeOfFile(item.cachedPath)) return nil;

    int64_t length = 0;
    NSString *path = UYTPartialPath(item, request.URL, &length);
    if (!path) return nil;

    UYTRangeDownload *transfer = [self new];
    transfer.item = item;
    transfer.manager = manager;
    transfer.request = request;
    transfer.progress = progress;
    transfer.destination = destination;
    transfer.completion = completion;
    transfer.length = length;
    transfer.partialPath = path;
    int64_t offset = UYTSizeOfFile(transfer.partialPath);
    // Only resume at a confirmed boundary, even after an interrupted write.
    if (!offset || offset >= length || offset % UYTPartSize) {
        [[NSFileManager defaultManager] removeItemAtPath:transfer.partialPath error:nil];
        offset = 0;
    }
    UYTDebugInfo(@"[UYTPipeline] ranged offset=%lld length=%lld", offset, length);
    NSURLSessionDownloadTask *task = [transfer taskAtOffset:offset];
    if (task) objc_setAssociatedObject(item, &UYTPartialPathKey, transfer.partialPath, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return task;
}

+ (void)prepareToResumeItem:(DownloadItem *)item {
    // Let uYou use its own resume data for transfers begun before this fix.
    if (!item.downloadTask && !UYTSizeOfFile(item.cachedPath) && UYTPartialPath(item, item.remoteURL, NULL))
        [item createDownloadTask];
}

+ (BOOL)cancelItem:(DownloadItem *)item {
    @synchronized (item) {
        NSString *path = objc_getAssociatedObject(item, &UYTPartialPathKey);
        NSURLSessionDownloadTask *task = item.downloadTask;
        if (!path && !task) path = UYTPartialPath(item, item.remoteURL, NULL);
        if (!path) return NO;
        item.downloadTask = nil;
        [task cancel];
        // uYou sets status before calling cancelDownloadTask (3 paused, 4 cancelled).
        if (item.status != 3) {
            [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
            objc_setAssociatedObject(item, &UYTPartialPathKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        return YES;
    }
}

// AF calls its destination block on the session's delegate queue while the
// temporary file is valid. Only expose the final path after validating every byte.
- (BOOL)appendFile:(NSURL *)file offset:(int64_t)offset error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (!offset) return [fm moveItemAtURL:file toURL:[NSURL fileURLWithPath:_partialPath] error:error];

    NSData *data = [NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:error];
    if (!data) return NO;
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingToURL:[NSURL fileURLWithPath:_partialPath] error:error];
    if (!handle) return NO;
    unsigned long long end = 0;
    BOOL ok = [handle seekToEndReturningOffset:&end error:error] && end == offset &&
              [handle writeData:data error:error];
    if (!ok && end == offset) [handle truncateAtOffset:offset error:nil];
    return [handle closeAndReturnError:ok ? error : nil] && ok;
}

- (NSURLSessionDownloadTask *)taskAtOffset:(int64_t)offset {
    int64_t count = MIN(UYTPartSize, _length - offset);
    NSString *bounds = [NSString stringWithFormat:@"%lld-%lld", offset, offset + count - 1];
    NSMutableURLRequest *request = [_request mutableCopy];
    [request setValue:[@"bytes=" stringByAppendingString:bounds] forHTTPHeaderField:@"Range"];

    __block __weak NSURLSessionDownloadTask *task;
    __block NSError *writeError;
    __block BOOL accepted = NO;
    __block BOOL finished = NO;
    NSProgress *overall = [NSProgress discreteProgressWithTotalUnitCount:_length];
    NSURLSessionDownloadTask *next = [_manager downloadTaskWithRequest:request progress:^(NSProgress *part) {
        if (!self.progress || self.item.downloadTask != task || !task) return;
        int64_t base = part.totalUnitCount == self.length ? 0 : offset;
        overall.completedUnitCount = MIN(self.length, base + part.completedUnitCount);
        self.progress(overall);
    } destination:^NSURL *(NSURL *file, NSURLResponse *response) {
        DownloadItem *item = self.item;
        @synchronized (item) {
            if (!task || item.downloadTask != task) return nil;
            if (![response isKindOfClass:[NSHTTPURLResponse class]]) return nil;
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
            int64_t size = UYTSizeOfFile(file.path);
            NSString *expected = [NSString stringWithFormat:@"bytes %@/%lld", bounds, self.length];
            NSString *actual = [http valueForHTTPHeaderField:@"Content-Range"];
            BOOL validPart = http.statusCode == 206 && size == count && [actual isEqualToString:expected];
            if (!validPart && !(http.statusCode == 200 && size == self.length)) {
                UYTDebugWarn(@"[UYTPipeline] expected %@, got HTTP %ld %@ (%lld bytes)",
                             expected, (long)http.statusCode, actual, size);
                return nil;
            }
            if (size == self.length) {
                // A single part, or a server ignoring Range. Let AF move it.
                finished = accepted = YES;
                return self.destination(file, response);
            }
            NSError *error = nil;
            accepted = [self appendFile:file offset:offset error:&error];
            writeError = error;
            finished = accepted && offset + count == self.length;
            return nil; // The validated bytes are already in our partial file.
        }
    } completionHandler:^(NSURLResponse *response, NSURL *file, NSError *error) {
        DownloadItem *item = self.item;
        @synchronized (item) {
            if (!task || item.downloadTask != task) return;
            NSFileManager *fm = [NSFileManager defaultManager];
            if (!error && !accepted) error = writeError ?: [NSError errorWithDomain:NSURLErrorDomain
                code:NSURLErrorBadServerResponse userInfo:nil];
            if (!error && !finished) {
                item.downloadTask = [self taskAtOffset:offset + count];
                if (item.downloadTask) {
                    [item.downloadTask resume];
                    return;
                }
                error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnknown userInfo:nil];
            }
            if (!error && !file) {
                NSURL *partial = [NSURL fileURLWithPath:self.partialPath];
                file = self.destination(partial, response);
                if (file) [fm moveItemAtURL:partial toURL:file error:&error];
            }
            if (!error && UYTSizeOfFile(file.path) != self.length)
                error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotWriteToFile userInfo:nil];
            if (error) {
                item.downloadTask = nil;
            } else {
                [fm removeItemAtPath:self.partialPath error:nil];
                objc_setAssociatedObject(item, &UYTPartialPathKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            }
        }
        self.completion(response, file, error);
    }];
    task = next;
    return next;
}
@end
