# dictation-safety Specification

## Purpose
Диктовка сохраняет управляемость записи и защищает пользовательский текст при смене фокуса и асинхронном распознавании.

## Requirements

### Requirement: Recording lifecycle
The application SHALL remember release and cancellation during startup and SHALL stop after physical hotkey release even during synthetic typing.

#### Scenario: Release while starting
- **WHEN** the user releases the shortcut before capture starts
- **THEN** capture is stopped without leaving an orphan session

### Requirement: Safe text ownership
The application SHALL stop editing after foreign input or loss of the original focused element, including correction and cancellation. Failed target activation SHALL abort paste and auto-send.

#### Scenario: Edit during correction
- **WHEN** the user moves the cursor before correction finishes
- **THEN** the transcript is saved without editing or sending the field

#### Scenario: Cancel after detaching
- **WHEN** Escape cancels a session after foreign input
- **THEN** no backward deletion is sent

### Requirement: Responsive recognition
The application SHALL run synchronous inference outside the UI executor with serialized access to each model.

#### Scenario: Recognition in progress
- **WHEN** a recording is being transcribed
- **THEN** the UI executor remains available for input and cancellation

### Requirement: Consistent audio capture
Both recording modes SHALL honor microphone selection and reject audio without speech energy before batch recognition.

#### Scenario: Silent batch capture
- **WHEN** a recording contains no speech
- **THEN** no batch transcript is inserted

### Requirement: Private diagnostics
The system SHALL log state names without transcript payloads.

#### Scenario: Dictation completed
- **WHEN** the completed state contains text
- **THEN** logs contain only the state name
