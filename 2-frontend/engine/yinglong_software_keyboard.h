// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

namespace Core {
class System;
}

namespace Yinglong {

/// Replace yuzu-cmd's default software keyboard with the frontend-backed one.
/// Does nothing when the host did not provide the shared keyboard channel.
void RegisterSoftwareKeyboard(Core::System& system);

} // namespace Yinglong
