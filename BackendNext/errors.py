class ServiceError(Exception):
    """An error that can safely be returned to the app."""

    def __init__(self, status_code: int, detail: str, *, retry_after: int | None = None):
        super().__init__(detail)
        self.status_code = status_code
        self.detail = detail
        self.retry_after = retry_after
