# X++ source

Metadata for the custom model lives under `Metadata/`, in the layout `<Package>\<Model>\Ax<Type>\<Element>.xml`.

- Create the project and model in the IDE. Never hand-write `.rnrproj` or `.sln`.
- Agents add `.xpp` and AOT XML files directly in the model folder, one commit per element, compiling after each.
- Use extensions (CoC, events), not overlayering. See the `xpp-extension-patterns` skill.
- Reference metadata from a UDE stays outside this repository.
