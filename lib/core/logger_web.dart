import 'dart:js_interop';

@JS('console.log')
external void _consoleLog(JSAny? message);

@JS('console.warn')
external void _consoleWarn(JSAny? message);

@JS('console.error')
external void _consoleError(JSAny? message);

void writeLogInfo(String line) => _consoleLog(line.toJS);
void writeLogWarn(String line) => _consoleWarn(line.toJS);
void writeLogError(String line) => _consoleError(line.toJS);
