#import "ATVLog.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>
#include <stdarg.h>

NSString *ATVDataDir(void) {
    static NSString *directory;
    static dispatch_once_t once;

    dispatch_once(&once, ^{
        directory = @"/var/mobile/Library/Caches/ATVBrowser";
        [[NSFileManager defaultManager]
            createDirectoryAtPath:directory
            withIntermediateDirectories:YES
            attributes:nil
            error:NULL];
    });

    return directory;
}

void ATVLog(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);

    NSString *message =
        [[NSString alloc] initWithFormat:format arguments:arguments];

    va_end(arguments);

    NSString *path =
        [ATVDataDir() stringByAppendingPathComponent:@"atvbrowser.log"];

    int fd = open(path.fileSystemRepresentation,
                  O_WRONLY | O_CREAT | O_APPEND,
                  0600);

    if (fd < 0) return;

    fchmod(fd, 0600);

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm:ss.SSS";

    NSString *line = [NSString stringWithFormat:@"%@ %@\n",
        [formatter stringFromDate:[NSDate date]],
        message];

    write(fd, line.UTF8String, strlen(line.UTF8String));
    close(fd);
}
