#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#import "ATVRuntime.h"
#import "ATVLog.h"
#import "ATVBackRow.h"
#import "ATVBrowserScreen.h"

@interface ATVBrowserApplianceTemplate : NSObject
@end

@implementation ATVBrowserApplianceTemplate

- (NSArray *)applianceCategories {
    Class categoryClass = objc_getClass("BRApplianceCategory");
    if (!categoryClass) {
        ATVLog(@"BRApplianceCategory not found");
        return @[];
    }
    id category = [categoryClass categoryWithName:@"Browser"
                                       identifier:@"atvbrowser-main"
                                   preferredOrder:2];
    return category ? @[category] : @[];
}

- (id)controllerForIdentifier:(NSString *)identifier args:(id)args {
    ATVLog(@"Opening appliance controller: %@", identifier);
    return ATVHostControllerForScreen([[ATVBrowserScreen alloc] init]);
}

- (id)applianceController {
    return ATVHostControllerForScreen([[ATVBrowserScreen alloc] init]);
}

- (id)applianceControllerWithScene:(id)scene {
    (void)scene;
    ATVLog(@"Opening browser directly from appliance icon");
    return [self applianceController];
}

- (id)rootController {
    return [self applianceController];
}

@end

__attribute__((constructor))
static void ATVBrowserInit(void) {
    const char *superName = objc_getClass("BRBaseAppliance")
        ? "BRBaseAppliance"
        : "BRAppliance";

    Class cls = ATVCreateSubclass(
        "ATVBrowserAppliance",
        superName,
        [ATVBrowserApplianceTemplate class]
    );

    if (cls) {
        ATVLog(@"ATV Browser appliance class registered");
    } else {
        ATVLog(@"Failed to register ATV Browser appliance class");
    }
}
