allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Algunos plugins (por ejemplo file_picker 8.x) vienen configurados para
// compilarse con Android 34, pero otras dependencias de Flutter exigen
// compilar con Android 36 o más, y el APK no se genera. Esto obliga a TODOS
// los plugins a compilarse con el SDK 36. No cambia en qué teléfonos se
// puede instalar la app (eso lo decide minSdk en app/build.gradle.kts).
// Tiene que ir ANTES del bloque evaluationDependsOn de abajo.
subprojects {
    afterEvaluate {
        val android = extensions.findByName("android") ?: return@afterEvaluate
        try {
            android.javaClass
                .getMethod("compileSdkVersion", Int::class.javaPrimitiveType)
                .invoke(android, 36)
        } catch (e: Exception) {
            println("No se pudo ajustar compileSdk en ${project.name}: ${e.message}")
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
