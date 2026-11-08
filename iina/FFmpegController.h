//
//  FFmpegController.h
//  iina
//
//  Created by lhc on 9/6/2017.
//  Copyright © 2017 lhc. All rights reserved.
//

#import <Foundation/Foundation.h>


@interface FFThumbnail: NSObject

@property(nonatomic) NSImage * _Nullable image;
@property(nonatomic) double realTime;

@end


/// A range of the source timeline to keep when exporting a clip.
///
/// Times are measured in seconds from the start of the source file.
NS_ASSUME_NONNULL_BEGIN

@interface IINAClipSegment: NSObject

@property(nonatomic) double start;
@property(nonatomic) double end;

- (instancetype)initWithStart:(double)start end:(double)end;

@end

NS_ASSUME_NONNULL_END


@protocol FFmpegControllerDelegate <NSObject>

/**
 A notification being sent
 */
- (void)didUpdateThumbnails:(nullable NSArray<FFThumbnail *> *)thumbnails forFile:(nonnull NSString *)filename withProgress:(NSInteger)progress;

/**
 Did generated thumbnails for the video.
 */
- (void)didGenerateThumbnails:(nonnull NSArray<FFThumbnail *> *)thumbnails forFile:(nonnull NSString *)filename succeeded:(BOOL)succeeded;

@end


@interface FFmpegController: NSObject

@property(nonatomic, weak) id<FFmpegControllerDelegate> _Nullable delegate;

@property(nonatomic) NSInteger thumbnailCount;

/// Initializes and returns an image object with the contents of the specified URL
///
/// At this time, the normal [NSImage](https://developer.apple.com/documentation/appkit/nsimage/1519907-init)
/// initializer will fail to create an image object if the image file was encoded in [JPEG XL](https://jpeg.org/jpegxl/) format.
/// In older versions of macOS this will also occur if the image file was encoded in [WebP](https://en.wikipedia.org/wiki/WebP/)
/// format. As these are supported formats for screenshots it is desirable to have an alternative method for creating image objects that
/// supports these formats so that a screenshot preview can be displayed as is done for other screenshot formats. This method is
/// intended to be used when the normal AppKit supplied initializer is unable to create an image.
/// - Attention: This method only supports decoding JPEG XL and WebP encoded images. It is not intended to replace the normal
///       AppKit supplied initializer.
/// - Parameter url: The URL identifying the image.
/// - Returns: An initialized NSImage object or null if the method cannot create an image representation from the contents of the
///       specified URL.
+ (nullable NSImage *)createNSImageWithContentsOfURL:(nonnull NSURL *)url;

- (void)generateThumbnailForFile:(nonnull NSString *)file
                      thumbWidth:(int)thumbWidth;

/// Read artwork from the file with the given URL.
///
/// This method will open the file and search the streams for one that contains front cover artwork. If found the image data will be read
/// from the stream and an `NSImage` will be constructed and returned.
/// - Parameter url: URL of the file to read artwork from.
/// - Returns: An initialized NSImage object containing the artwork or null if no artwork was found.
+ (nullable NSImage *)readArtworkFromURL:(nonnull NSURL *)url;

+ (nullable NSDictionary *)probeVideoInfoForFile:(nonnull NSString *)file;

/// Export the given ranges of the source file into a new file using stream copy.
///
/// The selected ranges are exported in the order they appear in the array and concatenated into a
/// single output file. No re-encoding is performed, so the cuts are aligned to keyframes. This
/// method returns immediately; the work is performed on a background queue.
/// - Parameters:
///   - segments: Ranges to keep, in seconds.
///   - inputFile: Path of the source file. The source file is never modified.
///   - outputFile: Path of the file to create. Must not be the same as the input file.
///   - progress: Called on the main queue with a value between 0 and 1.
///   - completion: Called on the main queue when the export finishes.
- (void)exportSegments:(nonnull NSArray<IINAClipSegment *> *)segments
               fromFile:(nonnull NSString *)inputFile
                 toFile:(nonnull NSString *)outputFile
               progress:(nullable void (^)(double progress))progress
             completion:(nonnull void (^)(BOOL succeeded, NSString * _Nullable errorMessage))completion;

/// Ask an in progress export to stop. The partially written output file is removed.
- (void)cancelExport;

@end
