#include "waddle_revenuecat.h"
#include "core/config/engine.h"
#include "core/object/class_db.h"
#import <Foundation/Foundation.h>
#import "WaddleRevenueCatBridge-Swift.h"

static WaddleRevenueCat *plugin = nullptr;

void WaddleRevenueCat::_bind_methods() {
    ClassDB::bind_method(D_METHOD("dispatch", "json"), &WaddleRevenueCat::dispatch);
    ClassDB::bind_method(D_METHOD("_completed", "json"), &WaddleRevenueCat::completed);
    ADD_SIGNAL(MethodInfo("completed", PropertyInfo(Variant::STRING, "json")));
}

void WaddleRevenueCat::dispatch(const String &json) {
    CharString utf8 = json.utf8();
    NSString *request = [NSString stringWithUTF8String:utf8.get_data()];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[WWRevenueCatBridge shared] dispatch:request];
    });
}

void WaddleRevenueCat::completed(const String &json) { emit_signal("completed", json); }

void init_waddle_revenuecat() {
    ClassDB::register_class<WaddleRevenueCat>();
    plugin = memnew(WaddleRevenueCat);
    Engine::get_singleton()->add_singleton(Engine::Singleton("WaddleRevenueCat", plugin));
    dispatch_async(dispatch_get_main_queue(), ^{
        [WWRevenueCatBridge shared].completion = ^(NSString *json) {
            if (plugin != nullptr) {
                plugin->call_deferred("_completed", String::utf8(json.UTF8String));
            }
        };
    });
}

void deinit_waddle_revenuecat() {
    dispatch_async(dispatch_get_main_queue(), ^{ [WWRevenueCatBridge shared].completion = nil; });
    Engine::get_singleton()->remove_singleton("WaddleRevenueCat");
    if (plugin != nullptr) { memdelete(plugin); plugin = nullptr; }
}
