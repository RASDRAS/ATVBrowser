#import <UIKit/UIKit.h>
#import "ATVRuntime.h"

@interface NSObject (ATVBackRow)

- (id)categoryWithName:(id)name identifier:(id)identifier preferredOrder:(float)order;

- (id)stack;
- (void)pushController:(id)controller;
- (void)popController;
- (id)peekController;
- (id)controllers;

- (int)remoteAction;
- (unsigned int)originator;
- (double)timeStamp;

- (char)brEventAction:(id)event;

- (void)wasPushed;
- (void)wasPopped;
- (void)wasExhumed;
- (void)wasBuried;

- (id)applianceCategories;
- (id)applianceController;
- (id)controllerForIdentifier:(id)identifier args:(id)args;

@end

static inline int ATVEventValue(id event) {
    return ((int (*)(id, SEL))objc_msgSend)(
        event,
        sel_registerName("value")
    );
}

