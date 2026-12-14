---
name: xpp-extension-patterns
description: Extension-only X++ patterns - Chain of Command, event handlers, table/form/EDT/enum extensions, data model rules, naming. Use when designing or writing any X++ change.
---
# X++ extension patterns

Source: [Class extension - Method wrapping and Chain of Command](https://learn.microsoft.com/dynamics365/fin-ops-core/dev-itpro/extensibility/method-wrapping-coc), [Extensibility home page](https://learn.microsoft.com/dynamics365/fin-ops-core/dev-itpro/extensibility/extensibility-home-page). The CoC rules are from the first page; the event attribute signatures below are from memory (UNVERIFIED), so confirm them on Learn before use.

## Pick the lightest mechanism
1. Configuration or standard feature (check Learn first).
2. Extension element: add fields, field groups, indexes, relations, enum values, EDT changes, form controls, menu items, security.
3. Event handler: pre/post handlers on standard methods, data events, form events, delegates.
4. Chain of Command (CoC) when you must change behaviour around a method.
Never overlay.

## Chain of Command
```xpp
[ExtensionOf(classStr(SomeStandardClass))]
final class SomeStandardClass_Pfx_Extension  // <Element>_<Prefix>_Extension (must end in _Extension)
{
    public void doSomething(str _message)
    {
        // pre logic
        next doSomething(_message);          // call next exactly once, unconditionally
        // post logic
    }
}
```
- The extension class is `final`; both the class name and its XML filename **must** end in `_Extension` (`<Element>_<Prefix>_Extension`, verified by `xppc` 7.0.8199.82).
- Wrap public and protected methods; private methods cannot be wrapped. A method marked `[Wrappable(false)]` cannot be wrapped.
- Call `next` unless the standard method is `[Replaceable]`. Never put `next` inside a conditional, loop or try without care; the compiler and BP flag it.
- Wrapping form-nested concepts (datasource, field, control) is done in a form extension class `[ExtensionOf(formDataSourceStr(Form, DS))]`, `formControlStr`, etc.
- Instance state of the extended class is reached through `this`; new state goes in your extension class only if it is not instance-persistent. Prefer a new table field.

## Events
- Data events: `[DataEventHandler(tableStr(CustTable), DataEventType::Inserting)] public static void onInserting(Common _c, DataEventArgs _e) {}`
- Pre/post: `[PreHandler(...)]`/`[PostHandler(...)]` on a method of a standard class; prefer CoC when you need the return value.
- Delegates: `[SubscribesTo(classStr(Cls), delegateStr(Cls, myDelegate))]` on a static method.
- Form events: `[FormEventHandler(formStr(F), FormEventType::Initialized)]`, `[FormControlEventHandler(formControlStr(F, C), FormControlEventType::Clicked)]`.

## Data model
- New elements get `D365_PREFIX`; extension elements are named `<Element>.<PrefixExtension>`.
- Fields get a label (`@YourLabelFile:Id`), a help text, and an EDT or enum. Extend EDTs/enums rather than creating look-alikes.
- Add security privileges for new menu items; reuse standard duties where they fit.
- Keep the model free of hard-coded strings, `select *` on large tables and cross-company loops without `crossCompany`.

## Process
Copy the nearest existing standard extension as the template, write to the custom model, compile, commit one element at a time.
