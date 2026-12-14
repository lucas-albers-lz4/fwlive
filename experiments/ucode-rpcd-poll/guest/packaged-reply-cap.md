# Installed serialized reply-cap fixture

Pass `--synthetic-reply-cap` as the final argument to the
[package guest check](../package/README.md#build-locally). While testing the authorized poll, the fixture temporarily binds a
private copy of the installed collector that reads fixed bytes from a
local file. The installed capture and publication logic remains in use.

The collector publishes an exactly 4 MiB sample byte for byte. One
additional byte causes a direct collector failure with empty stdout.
The existing HTTP session gets the typed read failure before filtering
or writing adaptive feedback. The original collector hash is restored,
and the normal role, owner cleanup and downgrade checks still run.
This exercises serialized capture at the configured boundary using a
fixed source. A live logd reply is independently limited by its transport.
