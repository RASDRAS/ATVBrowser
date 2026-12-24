#import "ATVRuntime.h"
#include <stdlib.h>

static void ATVCopyMethods(Class source, Class destination) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(source, &count);

    for (unsigned int i = 0; i < count; i++) {
        SEL selector = method_getName(methods[i]);

        if (selector == @selector(load) ||
            selector == @selector(initialize)) {
            continue;
        }

        class_replaceMethod(
            destination,
            selector,
            method_getImplementation(methods[i]),
            method_getTypeEncoding(methods[i])
        );
    }

    free(methods);
}

Class ATVCreateSubclass(const char *name,
                        const char *superName,
                        Class templateClass) {
    Class existing = objc_getClass(name);
    if (existing) return existing;

    Class superClass = objc_getClass(superName);
    if (!superClass) return Nil;

    Class cls = objc_allocateClassPair(superClass, name, 0);
    if (!cls) return Nil;

    ATVCopyMethods(templateClass, cls);
    ATVCopyMethods(object_getClass(templateClass), object_getClass(cls));

    unsigned int count = 0;
    Protocol * __unsafe_unretained *protocols =
        class_copyProtocolList(templateClass, &count);

    for (unsigned int i = 0; i < count; i++) {
        class_addProtocol(cls, protocols[i]);
    }

    free(protocols);
    objc_registerClassPair(cls);

    return cls;
}

Class ATVSuperOf(const char *name) {
    Class cls = objc_getClass(name);
    return cls ? class_getSuperclass(cls) : Nil;
}

id ATVGet(id object, const char *key) {
    return objc_getAssociatedObject(
        object,
        (const void *)sel_registerName(key)
    );
}

void ATVSet(id object, const char *key, id value) {
    objc_setAssociatedObject(
        object,
        (const void *)sel_registerName(key),
        value,
        OBJC_ASSOCIATION_RETAIN_NONATOMIC
    );
}
