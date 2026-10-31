#ifndef WADDLE_REVENUECAT_H
#define WADDLE_REVENUECAT_H
#include "core/object/object.h"

class WaddleRevenueCat : public Object {
    GDCLASS(WaddleRevenueCat, Object);
protected:
    static void _bind_methods();
public:
    void dispatch(const String &json);
    void completed(const String &json);
};
void init_waddle_revenuecat();
void deinit_waddle_revenuecat();
#endif
