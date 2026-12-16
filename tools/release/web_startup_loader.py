#!/usr/bin/env python3
"""Make startup failures settle Godot's generated loader promises."""

import argparse
import hashlib
from pathlib import Path


# Reviewed Godot wrapper after the existing PCK memory patch.
INPUT_SHA256 = '067698a3eb99a2faf43a84135afa45b64bf0b208b586ac356d260959afacff37'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def repair(data):
    if digest(data) != INPUT_SHA256:
        raise ValueError('Unreviewed Godot Web loader: revalidate the startup rejection bridge')
    script = data.decode()

    def replace(old, new):
        nonlocal script
        if script.count(old) != 1:
            raise ValueError('Expected a single audited startup loader boundary')
        script = script.replace(old, new, 1)

    # Pull-based tracking avoids eager read-ahead buffering; downstream cancellation
    # stops the original reader cleanly.
    replace(
        """		const reader = response.body.getReader();
		return new Response(new ReadableStream({
			start: function (controller) {
				onloadprogress(reader, controller).then(function () {
					controller.close();
				});
			},
		}), { headers: response.headers });""",
        """		const reader = response.body.getReader();
		let cancelled = false;
		return new Response(new ReadableStream({
			pull: async function (controller) {
				if (cancelled || load_status.done) {
					if (!cancelled) controller.close();
					reader.releaseLock();
					return;
				}
				try {
					const result = await reader.read();
					if (cancelled) return;
					if (result.value) {
						controller.enqueue(result.value);
						load_status.loaded += result.value.length;
					}
					if (result.done) {
						load_status.done = true;
						reader.releaseLock();
						controller.close();
					}
				} catch (error) {
					load_status.done = true;
					reader.releaseLock();
					if (!cancelled) controller.error(error);
				}
			},
			cancel: function (reason) {
				cancelled = true;
				load_status.done = true;
				return reader.cancel(reason);
			},
		}, { highWaterMark: 0 }), { headers: response.headers });""",
    )

    # Emscripten's instantiateWasm callback returns synchronously but the
    # rejection belongs to the browser shell's engine initialization promise.
    replace('Config.prototype.getModuleConfig = function (loadPath, response) {',
            'Config.prototype.getModuleConfig = function (loadPath, response, onFailure, readWasm) {')
    replace(
        """				if (typeof (WebAssembly.instantiateStreaming) !== 'undefined') {
					WebAssembly.instantiateStreaming(Promise.resolve(r), imports).then(done);
				} else {
					r.arrayBuffer().then(function (buffer) {
						WebAssembly.instantiate(buffer, imports).then(done);
					});
				}""",
        """				const wasmResponse = r;
				async function instantiate() {
					if (typeof WebAssembly.instantiateStreaming === 'function') {
						try {
							return await WebAssembly.instantiateStreaming(Promise.resolve(wasmResponse), imports);
						} catch (error) {
							// A rejected stream or unsupported streaming path can recover.
							// Compile and link errors must still reach the startup notice.
							if (error?.name !== 'TypeError') throw error;
						}
					}
					let bytes;
					if (!wasmResponse.bodyUsed) {
						try {
							bytes = await wasmResponse.arrayBuffer();
						} catch (error) {
							if (error?.name !== 'TypeError') throw error;
						}
					}
					// The ordinary buffered loader retries until the whole body arrives.
					if (bytes === undefined) bytes = await readWasm();
					return WebAssembly.instantiate(bytes, imports);
				}
				instantiate().then(done).catch(onFailure);""",
    )
    replace(
        """const cloned = new Response(response.clone().body, { 'headers': [['content-type', 'application/wasm']] });
							Godot(me.config.getModuleConfig(loadPath, cloned)).then(function (module) {""",
        """const cloned = new Response(response.body, { 'headers': [['content-type', 'application/wasm']] });
							const wasmPath = `${loadPath}.wasm`;
							const readWasm = () => preloader.loadPromise(wasmPath, me.config.fileSizes[wasmPath]);
							Godot(me.config.getModuleConfig(loadPath, cloned, reject, readWasm)).then(function (module) {""",
    )
    replace(
        """									resolve();
								});
							});
						});
					});
				}
				preloader.setProgressFunc""",
        """									resolve();
								}).catch(reject);
							}).catch(reject);
						}).catch(reject);
					});
				}
				preloader.setProgressFunc""",
    )
    return script.encode()


def apply(path):
    before = path.read_bytes()
    after = repair(before)
    path.write_bytes(after)
    return {'input_sha256': digest(before), 'output_sha256': digest(after),
            'operation': 'Recover interrupted WebAssembly transfers and propagate terminal startup rejections'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('input', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    with args.output.open('xb') as output:
        output.write(repair(args.input.read_bytes()))


if __name__ == '__main__':
    main()
