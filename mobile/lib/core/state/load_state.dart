enum LoadStatus { idle, loading, success, empty, error }

final class LoadState<T> {
  const LoadState({
    required this.status,
    this.data,
    this.error,
    this.isStale = false,
  });

  const LoadState.idle()
    : status = LoadStatus.idle,
      data = null,
      error = null,
      isStale = false;

  final LoadStatus status;
  final T? data;
  final Object? error;
  final bool isStale;

  LoadState<T> loading() =>
      LoadState(status: LoadStatus.loading, data: data, isStale: data != null);

  LoadState<T> success(T value) =>
      LoadState(status: LoadStatus.success, data: value);

  LoadState<T> failure(Object failure) => LoadState(
    status: LoadStatus.error,
    data: data,
    error: failure,
    isStale: data != null,
  );
}
