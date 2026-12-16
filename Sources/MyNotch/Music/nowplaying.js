// Since macOS 15.4 only Apple-signed processes may read MediaRemote, so this runs inside /usr/bin/osascript.
ObjC.import('Foundation');
ObjC.import('unistd');

const PREFIX = 'kMRMediaRemoteNowPlayingInfo';
const INTERVAL = 0.5;

function run(argv) {
  $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
  if (argv[0] === 'command') {
    ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
    $.MRMediaRemoteSendCommand(Number(argv[1]), $());
    delay(0.2);
  } else if (argv[0] === 'seek') {
    ObjC.bindFunction('MRMediaRemoteSetElapsedTime', ['void', ['double']]);
    $.MRMediaRemoteSetElapsedTime(Number(argv[1]));
    delay(0.2);
  } else {
    stream();
  }
}

function stream() {
  const request = $.NSClassFromString('MRNowPlayingRequest');
  const output = $.NSFileHandle.fileHandleWithStandardOutput;
  const emit = value => output.writeData($(JSON.stringify(value) + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
  const parent = $.getppid();
  let lastLine = null;
  let lastKey = null;
  let artwork = null;

  while ($.getppid() === parent) {
    const started = Date.now();
    const track = snapshot(request);
    const line = JSON.stringify(track);
    if (line !== lastLine) {
      emit(track);
      lastLine = line;
    }

    const key = JSON.stringify([track.title, track.artist, track.album]);
    if (key !== lastKey) {
      lastKey = key;
      if (artwork) artwork.controller.endLoadingUpdates;
      artwork = track.title ? { controller: artworkController(), attempts: 0 } : null;
    }

    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(INTERVAL));
    if (artwork) {
      const data = artworkData(artwork.controller, track.title);
      if (data) emit({ artwork: data, title: track.title, artist: track.artist, album: track.album });
      if (data || ++artwork.attempts > 20) {
        artwork.controller.endLoadingUpdates;
        artwork = null;
      }
    }
    const rest = INTERVAL - (Date.now() - started) / 1000;
    if (rest > 0) delay(rest);
  }
}

function snapshot(request) {
  try {
    const info = request.localNowPlayingItem.nowPlayingInfo;
    const value = key => ObjC.unwrap(info.valueForKey(PREFIX + key));
    const title = value('Title');
    if (!title) return {};
    const client = request.localNowPlayingPlayerPath.client;
    const date = info.valueForKey(PREFIX + 'Timestamp');
    return {
      title: title,
      artist: value('Artist') || '',
      album: value('Album') || '',
      duration: value('Duration') || 0,
      elapsed: value('ElapsedTime') || 0,
      rate: value('PlaybackRate') || 0,
      timestamp: date ? date.timeIntervalSince1970 : null,
      playing: Boolean(request.localIsPlaying),
      bundle: ObjC.unwrap(client.parentApplicationBundleIdentifier) || ObjC.unwrap(client.bundleIdentifier) || null,
    };
  } catch (error) {
    return {};
  }
}

function artworkController() {
  const queue = $.NSClassFromString('MRPlaybackQueueRequest').defaultPlaybackQueueRequestWithRange({ location: 0, length: 1 });
  queue.artworkWidth = 300;
  queue.artworkHeight = 300;
  const destination = $.NSClassFromString('MRDestination').userSelectedDestination;
  const configuration = $.NSClassFromString('MRNowPlayingControllerConfiguration').alloc.initWithDestination(destination);
  configuration.requestPlaybackQueue = true;
  configuration.playbackQueueRequest = queue;
  const controller = $.NSClassFromString('MRNowPlayingController').alloc.initWithConfiguration(configuration);
  controller.beginLoadingUpdates;
  return controller;
}

function artworkData(controller, title) {
  try {
    const item = controller.response.playbackQueue.contentItems.objectAtIndex(0);
    if (ObjC.unwrap(item.metadata.title) !== title) return null;
    const data = item.artwork.imageData;
    return Number(data.length) > 0 ? ObjC.unwrap(data.base64EncodedStringWithOptions(0)) : null;
  } catch (error) {
    return null;
  }
}
