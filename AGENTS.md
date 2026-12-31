# Agent Instructions

This repository requires Alire GNAT 15. The root and tests crates pin
`gnat_native = "=15.2.1"`.

Do not run plain system `gnat*`, `gnatmake`, `gnatls`, `gnatprove`, or
`gprbuild` in this workspace. Use `alr exec -- ...` for compiler and builder
commands.

Preferred validation:

```sh
alr exec -- gnatls --version
alr build
alr exec -- gprbuild -P textrender.gpr
cd tests && alr build
cd tests && ./bin/tests
alr test
```

## Ada automation

Use Ada 2022 for automation, including builds, tests, fixture generators,
benchmarks, release checks and CI helpers. Do not create, generate, restore
or run scripts. This includes temporary wrappers and inline interpreter
commands. Use the existing compiled tools and pass arguments directly.
If a tool is missing, implement it in Ada and document how to build and
test it. Keep test inputs as data and use compiled helpers for executable
fixtures.

To regenerate the font collection, run
`alr exec -- gprbuild -P tests.gpr make_collection.adb` in `tests/`,
then `./bin/make_collection`. See [the font notice](tests/fixtures/fonts/NOTICE).

Run `alr test` from the repository root. Keep the build and test commands
as separate Alire actions in `alire.toml`.
