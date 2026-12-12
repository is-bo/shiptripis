from django.urls import path

from .photos import ProblemPhotoView
from .views import DealProblemsView

urlpatterns = [
    path(
        "deals/<int:pk>/problems/<int:problem_id>/photo",
        ProblemPhotoView.as_view(),
        name="deal-problem-photo",
    ),
    path("deals/<int:pk>/problems", DealProblemsView.as_view(), name="deal-problems"),
]
