<p align="center">
  <img src="assets/brand/hao-horizontal.png" alt="Hao JS" width="360">
</p>

# Hao JS

Hao runs JavaScript and TypeScript inside native applications. It can also run a
script from the command line. Applications can add their own modules alongside
Hao's built-in `std:` modules for files, HTTP, processes, tests, and more.

## Get started

Hao currently builds on macOS arm64. Install Cyna 0.10.0, Git, Python 3, curl,
Rust, CMake, and a C compiler first. The build uses `cyna` from `PATH` unless
`HAO_CYNA_BIN` is set.

```sh
git clone https://github.com/neucine/hao.git
cd hao
sh build.sh
./build/hao-cyna --version
```

Create `hello.ts`:

```ts
console.log("Hello from Hao");
```

Run it:

```sh
./build/hao-cyna hello.ts
```

To use Hao inside a native application, start with [embedding Hao](docs/embedding.md).

## Guides

- [HTTP](docs/http.md)
- [Native addons](docs/addons.md)
- [Telemetry](docs/telemetry.md)
- [Embedding Hao](docs/embedding.md)

Hao also loads compatible ES modules from `node_modules`. See the
[release guide](docs/releasing.md) if you maintain the runtime.
