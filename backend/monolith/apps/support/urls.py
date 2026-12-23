from django.urls import path

from .views import SupportChatView, SupportEvidenceView, SupportMessagesView

urlpatterns = [
    path("support/chat", SupportChatView.as_view(), name="support-chat"),
    path("support/messages", SupportMessagesView.as_view(), name="support-messages"),
    path(
        "support/messages/<int:pk>/evidence",
        SupportEvidenceView.as_view(),
        name="support-evidence",
    ),
]
