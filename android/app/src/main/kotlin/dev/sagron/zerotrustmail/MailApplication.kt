package dev.sagron.zerotrustmail

import android.app.Application
import bz.zerotrust.core.ZtBackgroundEngine

/**
 * Starts before anything else of the app, also when Android starts the
 * new-mail check or the outbox with no screen: gives their engine the
 * app's own channels (see MailCheck.attach), and lets go of what
 * WorkManager left with Android before this version.
 */
class MailApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        MailCheck.forgetOldWork(this)
        ZtBackgroundEngine.setSetup { context, engine, entrypoint ->
            if (entrypoint == "newMailCheck" || entrypoint == "outboxSend") {
                MailCheck.attach(context, engine)
            }
        }
    }
}
