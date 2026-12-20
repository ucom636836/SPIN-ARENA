#include "spin_native.h"

using namespace godot;

void SpinNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("version"), &SpinNative::version);
}

String SpinNative::version() const {
	return "spin_native 0.1";
}