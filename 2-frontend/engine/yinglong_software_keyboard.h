// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

namespace Core {
class System;
}

namespace Yinglong {

/// Replace yuzu-cmd's default software keyboard with the frontend-backed one.
/// Does nothing when the host did not provide the shared keyboard channel.
void RegisterSoftwareKeyboard(Core::System& system);

/// Apply a pause/resume request from eden_host with Core::System's native pause.
/// Called from the SDL main loop; does nothing when the host channel is absent.
void PollHostPause(Core::System& system);

} // namespace Yinglong
