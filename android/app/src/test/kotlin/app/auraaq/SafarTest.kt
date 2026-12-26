package app.auraaq

import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.content.Context
import android.location.Location
import java.util.Calendar
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class SafarTest {
    private val c: Context get() = RuntimeEnvironment.getApplication()
    private val nm get() = shadowOf(c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
    private val am get() = shadowOf(c.getSystemService(Context.ALARM_SERVICE) as AlarmManager)
    private val home = 24.70 to 46.70
    private val far = 21.48 to 39.19
    private var clock = 0L
    private fun title(id: Int) = nm.getNotification(id)?.extras?.getString("android.title")

    @Before fun setUp() {
        c.getSharedPreferences("auraaq_safar", 0).edit().clear().commit()
        clock = Calendar.getInstance().apply { set(2026, 11, 20, 9, 0, 0) }.timeInMillis
        Safar.now = { clock }
        Safar.set(c, true, "24.70,46.70", "24.70,46.70")
    }

    @After fun end() { Safar.now = System::currentTimeMillis }

    /** Half an hour later, at this place. */
    private fun at(p: Pair<Double, Double>?) {
        clock += 30 * 60_000
        Safar.where = { _, done -> done(p?.let { Location("t").apply { latitude = it.first; longitude = it.second } }) }
        var done = 0
        Safar.look(c) { done++ }
        assertEquals(1, done)
    }

    private fun answer() { (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(Safar.ASK) }

    @Test fun `stops on the way are not asked about, home is`() {
        at(home); at(home)
        at(24.5 to 45.5); at(24.5 to 45.5); at(24.5 to 45.5) // a long lunch
        at(22.5 to 42.0)
        assertNull(title(Safar.ASK))
        at(24.6 to 46.0)
        assertNull(title(Safar.ASK))
        at(24.75 to 46.65)
        assertEquals("Welcome back. Is your safar finished?", title(Safar.ASK))
        assertEquals(listOf("Yes", "Not yet"), nm.getNotification(Safar.ASK).actions.map { it.title })
        answer()
        repeat(6) { at(home) }
        assertNull(title(Safar.ASK)) // "Not yet": not again at once
    }

    @Test fun `resting far from home, once a day and never at night`() {
        val hours = mutableListOf<Int>()
        repeat(48 * 4) {
            at(far)
            if (title(Safar.ASK) != null) {
                hours += Calendar.getInstance().apply { timeInMillis = clock }.get(Calendar.HOUR_OF_DAY)
                answer()
            }
        }
        assertEquals(true, hours.size in 3..4)
        assertEquals(true, hours.all { it in 7..21 })
    }

    @Test fun `a new city is told once, and not where the times already are`() {
        at(23.0 to 43.0) // passing through
        assertNull(title(Safar.MOVED))
        at(far); at(far)
        assertNotNull(title(Safar.MOVED))
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(Safar.MOVED)
        repeat(4) { at(far) }
        assertNull(title(Safar.MOVED))
        assertEquals("21.48,39.19", Safar.state(c)["at"])
    }

    @Test fun `yes is kept until Auraaq took it, off clears everything`() {
        Safar.over(c)
        Safar.set(c, true, "24.70,46.70", "24.70,46.70")
        assertEquals(true, Safar.state(c)["over"])
        assertEquals(1, am.scheduledAlarms.size)
        Safar.set(c, false, "", "")
        assertEquals(false, Safar.state(c)["over"])
        assertEquals(0, am.scheduledAlarms.size)
        at(home)
        assertNull(title(Safar.ASK))
    }

    @Test fun `without a place it still makes sure it is not forgotten`() {
        repeat(47) { at(null) }
        assertNull(title(Safar.ASK))
        at(null)
        assertEquals("Is your safar finished?", title(Safar.ASK))
    }
}
