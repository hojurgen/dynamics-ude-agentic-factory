---
name: xpp-testing
description: Write SysTest unit tests for X++ extensions that run against a UDE. Use when implementing a TDD test case or reviewing test coverage.
---
# X++ unit testing (SysTest)

Source: [Testing and validation](https://learn.microsoft.com/dynamics365/fin-ops-core/dev-itpro/perf-test/testing-validation) and, for UDE, [Finance and operations testing](https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-testing). Re-check both before relying on details; the `[SysTestTarget]` attribute usage below is from memory (UNVERIFIED).

```xpp
[SysTestTarget(classStr(MyPfxExtendedClass), UtilElementType::Class)]
class MyPfxExtendedClassTest extends SysTestCase
{
    [SysTestMethod, Hookable(false)]
    public void testDefaultValueIsSet()
    {
        // arrange (create data), act, assert
        this.assertEquals(expected, actual);
    }
}
```
- Put tests in a separate model whose name contains "Test", referencing the model under test.
- `SysTestTransaction` modes: AutoRollback (default), LegacyRollback, LegacyRollbackWithUpdateTracking, None. Keep the default so tests leave no data behind.
- Create the data each test needs in the test; synthetic values only; never rely on demo data being present.
- One test per TDD test case; name it after the case ID (`testTc03_...`).
- On a UDE, tests execute in the cloud against the connected environment, so the model must be deployed first. Debugging from Test Explorer is not supported.
- Running: F&O Studio *Run Tests* or Visual Studio Test Explorer (human step). `SysTestConsole.17.0.exe` exists in the metadata `bin` folder, but its usage is **UNVERIFIED**.
- Anything UI-level goes to Playwright (`playwright-fno-testing`), not SysTest.
