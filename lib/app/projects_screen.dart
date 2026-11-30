import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/persistence.dart';
import '../data/repository.dart';
import '../state/state.dart';

class ProjectsScreen extends ConsumerStatefulWidget {
  const ProjectsScreen({super.key});

  @override
  ConsumerState<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends ConsumerState<ProjectsScreen> {
  late List<ProjectMeta> _items;

  @override
  void initState() {
    super.initState();
    ref.read(persistenceProvider).flush(); // counts/updated times are current
    _items = ref.read(repositoryProvider).list();
  }

  void _refresh() => setState(() => _items = ref.read(repositoryProvider).list());

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  Future<void> _rename(ProjectMeta m) async {
    final c = TextEditingController(text: m.name);
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Rename project'),
        content: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(d, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('OK')),
        ],
      ),
    );
    if (name != null) {
      ref.read(persistenceProvider).renameProject(m.id, name);
      ref.read(persistenceProvider).flush();
      _refresh();
    }
  }

  Future<void> _delete(ProjectMeta m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text("Delete '${m.name}'?"),
        content: Text('${m.featureCount} drawing(s) will be permanently deleted. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      ref.read(persistenceProvider).deleteProject(m.id);
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = ref.watch(projectProvider.select((s) => s.projectId));
    return Scaffold(
      appBar: AppBar(title: const Text('Projects')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          ref.read(persistenceProvider).newProject();
          Navigator.pop(context);
        },
        icon: const Icon(Icons.add),
        label: const Text('New project'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 90),
        children: [
          for (final m in _items)
            ListTile(
              leading: Icon(m.id == cur ? Icons.folder_open : Icons.folder_outlined),
              selected: m.id == cur,
              title: Text(m.name),
              subtitle: Text('${m.featureCount} drawings · ${_ago(m.updatedAt)}'),
              onTap: () {
                ref.read(persistenceProvider).openProject(m.id);
                Navigator.pop(context);
              },
              trailing: PopupMenuButton<String>(
                onSelected: (v) => v == 'rename' ? _rename(m) : _delete(m),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
