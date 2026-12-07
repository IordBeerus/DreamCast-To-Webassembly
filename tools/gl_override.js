// flycast-web's version of flycast-wasm's build/gl_override.js, passed to its
// build-prod.sh through GL_OVERRIDE.
//
// Like the original, glGetString reports OpenGL ES 3.0 version strings and asks
// WebGL for everything else. The difference is GL_EXTENSIONS: WebGL has no
// EXTENSIONS parameter, so getParameter(GL_EXTENSIONS) raised GL_INVALID_ENUM.
// RetroArch's gl_check_error then treated that as fatal while setting up the
// hardware renderer ("Cannot open video driver. Exiting..."), the core unloaded,
// and every game stayed on a black screen. GL_EXTENSIONS now returns the same
// empty list the original ended up with, without raising the error.
mergeInto(LibraryManager.library, {
  glGetString__deps: ['malloc'],
  glGetString: function(name) {
    if (typeof GL === 'undefined') GL = {};
    if (typeof GL.stringCache === 'undefined') GL.stringCache = {};
    if (typeof GL.stringCache[name] === 'number') return GL.stringCache[name];
    var ctx = (typeof GL.currentContext === 'object' && GL.currentContext) ? GL.currentContext.GLctx : null;
    var str;
    if (name === 0x1F02) {            // GL_VERSION
      str = 'OpenGL ES 3.0 WebGL 2.0';
    } else if (name === 0x8B8C) {     // GL_SHADING_LANGUAGE_VERSION
      str = 'OpenGL ES GLSL ES 3.00';
    } else if (name === 0x1F03) {     // GL_EXTENSIONS: not a WebGL parameter
      str = '';
    } else {
      str = ctx ? (ctx.getParameter(name) || '') : '';
    }
    var buf = _malloc(str.length + 1);
    stringToUTF8(str, buf, str.length + 1);
    if (ctx) GL.stringCache[name] = buf; // don't cache answers given before a context exists
    return buf;
  }
});
