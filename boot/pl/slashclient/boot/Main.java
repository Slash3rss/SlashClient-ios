package pl.slashclient.boot;

import java.io.File;
import java.lang.reflect.Proxy;
import java.net.InetAddress;
import java.net.URL;
import java.net.URLClassLoader;
import java.net.UnknownHostException;
import java.util.Arrays;
import java.util.Hashtable;
import java.util.jar.JarFile;
import javax.naming.NamingException;
import javax.naming.directory.BasicAttributes;
import javax.naming.directory.DirContext;
import javax.naming.directory.InitialDirContext;
import javax.naming.spi.NamingManager;

/**
 * Runs before the game, in the game's Java, and makes server addresses work. Many of them only lead to the real one, through an
 * SRV record, and the game looks these up by itself at the phone's DNS servers: iOS has no list of them to read, and may stop an
 * app that talks to the player's router. So iOS itself is asked instead (App/Dns.c).
 */
public class Main {
    public static void main(String[] args) throws Throwable {
        NamingManager.setInitialContextFactoryBuilder(wanted -> env -> (DirContext) Proxy.newProxyInstance(
            Main.class.getClassLoader(), new Class<?>[] {DirContext.class}, (self, method, given) -> switch (method.getName()) {
                case "getAttributes" -> attributes(given);
                case "close" -> null;
                case "getEnvironment" -> env;
                default -> throw new NamingException(method.getName() + " is not here");
            }));
        // asked once, Java remembers it: a mod can turn the desktop's windows on, which a phone does not have, and then no picture loads
        java.awt.GraphicsEnvironment.isHeadless();
        // the same with addresses: on 1.20 Fabric's own class loader would be the first to look for a way to find them, and would not find it
        try {
            InetAddress.getByName("localhost");
        } catch (UnknownHostException e) {
            System.err.println("localhost: " + e);
        }
        String check = System.getProperty("slash.check");
        if (check != null) check(check);
        // the game shows its own error screens; what gets past them must reach the log
        Class.forName(System.getProperty("slash.main")).getMethod("main", String[].class).invoke(null, (Object) args);
    }

    /**
     * One step of an installer of NeoForge or Forge: a program, with its libraries, given as "a.jar:b.jar" and then its arguments. Each
     * gets a class loader of its own, as in the installer, so that their libraries do not mix with the game's.
     */
    public static void step(String[] step) throws Throwable {
        String[] jars = step[0].split(":");
        var urls = new URL[jars.length];
        for (int i = 0; i < jars.length; i++) urls[i] = new File(jars[i]).toURI().toURL();
        String main;
        try (var jar = new JarFile(jars[0])) {
            main = jar.getManifest().getMainAttributes().getValue("Main-Class");
        }
        try (var own = new URLClassLoader(urls, ClassLoader.getPlatformClassLoader())) {
            Thread.currentThread().setContextClassLoader(own);
            own.loadClass(main).getMethod("main", String[].class).invoke(null, (Object) Arrays.copyOfRange(step, 1, step.length));
        }
    }

    private static BasicAttributes attributes(Object[] given) {
        var out = new BasicAttributes(true);
        if (given.length > 1 && given[1] instanceof String[] kinds && kinds.length == 1 && kinds[0].equals("SRV")) {
            String found = srv(given[0].toString());
            if (found != null) out.put("srv", found);
        }
        return out;
    }

    /** "priority weight port name." of the best record, or null. */
    private static native String srv(String name);

    /** Asks the way the game does, for the trial in the simulator. */
    private static void check(String server) {
        try {
            var env = new Hashtable<String, String>();
            env.put("java.naming.factory.initial", "com.sun.jndi.dns.DnsContextFactory");
            env.put("java.naming.provider.url", "dns:");
            var srv = new InitialDirContext(env).getAttributes("_minecraft._tcp." + server, new String[] {"SRV"}).get("srv");
            System.out.println("SRV of " + server + ": " + srv);
            if (srv != null) System.out.println("its address: " + InetAddress.getByName(srv.get().toString().split(" ", 4)[3]));
        } catch (Exception e) {
            e.printStackTrace();
        }
    }
}
