# Lista dos módulos do SnakeOptimizer. Os pontos de entrada (SnakeOptimizer.Console.ps1 e SnakeOptimizer.Gui.ps1) e as
# ações que rodam dentro da janela leem este arquivo; assim a lista existe em um lugar só.
#
#   Common  - tudo o que as ações usam (importado em todos os contextos)
#   Console - menus de texto (apenas SnakeOptimizer.Console.ps1)
#   Gui     - ponte entre a janela e as ações (apenas SnakeOptimizer.Gui.ps1, na thread da janela)
@{
    Common  = @(
        'Core',
        'Console',
        'Service',
        'Notify',
        'Shortcuts',
        'Shell',
        'Launcher',
        'AppUpdate',
        'Cleanup',
        'CleanupTools',
        'UserProfiles',
        'Repair',
        'Software',
        'Network',
        'NetworkTools',
        'Diagnostics',
        'WindowsUpdate',
        'Startup',
        'Hardware',
        'Utilities',
        'Security',
        'BitLocker',
        'Reports',
        'Tweaks',
        'Backup',
        'WindowsFeatures',
        'PreinstalledApps',
        'Maintenance',
        'Schedule',
        'Catalog',
        'Journal',
        'WindowsSupport',
        'RegistryCleaner',
        'Performance',
        'Drivers',
        'Checkup',
        'Agent',
        'SnakeTools',
        'Navigation',
        'Home'
    )

    Console = @(
        'Menus'
    )

    Gui     = @(
        'GuiHost',
        'GuiDesign'
    )
}
