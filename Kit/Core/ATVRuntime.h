#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

Class ATVCreateSubclass(const char *name, const char *superName, Class templateClass);
Class ATVSuperOf(const char *name);

#define ATV_SUPER(clsName, RetType, obj) \
({ \
    struct objc_super s = { (obj), ATVSuperOf(clsName) }; \
    ((RetType (*)(struct objc_super *, SEL))objc_msgSendSuper)(&s, _cmd); \
})

#define ATV_UNPAREN(...) __VA_ARGS__

#define ATV_SUPER_ARGS(clsName, RetType, ArgTypes, obj, ...) \
({ \
    struct objc_super s = { (obj), ATVSuperOf(clsName) }; \
    ((RetType (*)(struct objc_super *, SEL, ATV_UNPAREN ArgTypes))objc_msgSendSuper)(&s, _cmd, __VA_ARGS__); \
})

id ATVGet(id obj, const char *key);
void ATVSet(id obj, const char *key, id value);
