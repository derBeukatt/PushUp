/// Domain enums persisted by the local database.
///
/// Keeping these in the domain layer means both the database and future
/// feature code can depend on the same vocabulary.
enum WorkoutSessionStatus { completed, discarded }

enum VacationMode { vacation, sickness }
