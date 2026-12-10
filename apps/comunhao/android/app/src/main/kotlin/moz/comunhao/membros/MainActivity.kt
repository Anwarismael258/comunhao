package moz.comunhao.membros

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        createComunhaoNotificationChannels()
    }

    private fun createComunhaoNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannels(
            listOf(
                NotificationChannel(
                    "comunhao_general",
                    "Notificações da Comunhão",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Pedidos, mensagens e actividades da igreja."
                    lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                },
                NotificationChannel(
                    "comunhao_verse",
                    "Versículo do dia",
                    NotificationManager.IMPORTANCE_HIGH,
                ).apply {
                    description = "Um versículo bíblico para a jornada diária."
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                },
            ),
        )
    }
}
