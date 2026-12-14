#import <Foundation/Foundation.h>

typedef void (^UYTDownloadProgress)(NSProgress *);
typedef NSURL *(^UYTDownloadDestination)(NSURL *, NSURLResponse *);
typedef void (^UYTDownloadCompletion)(NSURLResponse *, NSURL *, NSError *);

@interface AFURLSessionManager : NSObject
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)request
                                            progress:(UYTDownloadProgress)progress
                                         destination:(UYTDownloadDestination)destination
                                   completionHandler:(UYTDownloadCompletion)completion;
@end

@interface DownloadItem : NSObject
@property (nonatomic, strong) NSString *videoID;
@property (nonatomic, strong) NSString *filePath;
@property (nonatomic, strong) NSString *cachedPath;
@property (nonatomic, strong) NSURL *remoteURL;
@property (nonatomic, strong) NSURLSessionDownloadTask *downloadTask;
@property (nonatomic, assign) NSUInteger status;
- (void)createDownloadTask;
@end

@interface UYTRangeDownload : NSObject
+ (NSURLSessionDownloadTask *)taskForItem:(DownloadItem *)item
                                  manager:(AFURLSessionManager *)manager
                                  request:(NSURLRequest *)request
                                 progress:(UYTDownloadProgress)progress
                              destination:(UYTDownloadDestination)destination
                               completion:(UYTDownloadCompletion)completion;
+ (BOOL)cancelItem:(DownloadItem *)item;
+ (void)prepareToResumeItem:(DownloadItem *)item;
@end
