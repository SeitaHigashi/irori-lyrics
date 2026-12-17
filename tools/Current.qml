import QtQuick

// AI tool lyrics.current: the line being sung now (and the whole lyrics on request) for the song the player has.
QtObject {
  required property var api
  function run(args, reply) {
    const s = api.state;
    s.aiReady(() => {
      const r = s.aiNow(args.all === true);
      reply(r.error ? { error: r.error } : { data: r.data });
    });
  }
}
