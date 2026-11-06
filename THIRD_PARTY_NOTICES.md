# Third-Party Notices

## Catse VRMod

Source: local `vrmod-addon`, revision `d9580f4fcf0889e44d172dbd9f974e10db01585e`.

The reduced SteamVR controller bindings in `lua/vrmod2/input/cl_bindings.lua` are adapted from `lua/vrmod/vrmod_steamvr_bindings.lua`. The projection conversion in `lua/vrmod2/render/sh_projection.lua` follows `lua/vrmod/vrmod.lua`. The OpenVR adapter implements the legacy module contract, without copying the complete addon or its global state.

Changes: reduced presentation-only actions, independent DATA directory, preserving generated files, explicit module factories, validated projection matrices and separate eye transforms. Asymmetric projection now samples bounded rectangles from symmetric overscan views instead of the original out-of-range UV shifting or GMod offcenter rendering. No endorsement by the original author is implied.

```text
Copyright (c) 2021 Catse

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    1. Redistributions of source code must retain the above copyright notice,
       this list of conditions and the following disclaimer.
    2. Redistributions in binary form must reproduce the above copyright notice,
       this list of conditions and the following disclaimer in the documentation
       and/or other materials provided with the distribution.
    3. Neither the name of the copyright holder nor the names of its
       contributors may be used to endorse or promote products derived from this
       software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED.
IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT,
INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING,
BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE
OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF
ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

The native VRMod DLL remains an external dependency and is not redistributed in this addon. Licensing and reproducible provenance of a future native distribution require separate review.
