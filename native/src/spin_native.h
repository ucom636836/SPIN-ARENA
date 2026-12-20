#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot {

// M3: native versions of the analytic contact code. GDScript keeps the
// reference implementation and uses this class only if it is loaded.
class SpinNative : public RefCounted {
	GDCLASS(SpinNative, RefCounted)

protected:
	static void _bind_methods();

public:
	String version() const;
};

} // namespace godot